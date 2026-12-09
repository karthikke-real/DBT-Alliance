import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CurrentPageReference } from 'lightning/navigation';
import getGrantTeamResponseItems from '@salesforce/apex/GrantTeamResponseItemsController.getGrantTeamResponseItems';
import saveGrantTeamResponseItems from '@salesforce/apex/GrantTeamResponseItemsController.saveGrantTeamResponseItems';
import rejectGrantsTeamResponse from '@salesforce/apex/GrantTeamResponseItemsController.rejectGrantsTeamResponse';

// Display order for Eligibility_Check_List__c.Section__c - the picklist's own defined order
// (matches the source "Application Processing Checklists" doc's A/B/C/... lettering). A
// section not in this list (shouldn't happen, but a new picklist value could outrun this list)
// is appended after all of these, in whatever order it's first seen.
const SECTION_ORDER = [
    'Applicant',
    'Proposal',
    'Host Institution',
    'Letter',
    'Overall comment',
    'Comparison with prelim',
    'Human/animal sections',
    'Other grants',
    'WOHI',
    'Attachments',
    'Budget check'
];
const UNSECTIONED_LABEL = 'General';

export default class GrantsManagerResponseItems extends LightningElement {
    @api recordId;

    responseItems = [];
    isLoading = false;
    isSaving = false;
    hasLoaded = false;
    pageRecordId;
    responseId;
    isSubmitted = false;

    get isSaveDisabled() {
        return this.isSaving || this.isSubmitted;
    }

    // Reject reveal panel state - independent of isSubmitted (a Grants Team Member can reject
    // whether or not their checklist answers were already saved).
    showRejectionPanel = false;
    rejectionReason = '';
    isRejecting = false;

    // Custom Yes/No dropdown state (replaces lightning-combobox for Boolean items, matching the
    // pill-style dropdown used elsewhere, e.g. myEligibilityChecks' filter dropdowns). Only one
    // row's dropdown can be open at a time.
    openDropdownItemId = null;
    attemptedSave = false;

    get yesNoOptions() {
        return [
            { label: 'Yes', value: 'Yes' },
            { label: 'No', value: 'No' }
        ];
    }

    get hasItems() {
        return this.responseItems && this.responseItems.length > 0;
    }

    // Groups the flat responseItems list into Section__c sections, in SECTION_ORDER, each with
    // its own 1-based numbering (restarts per section) and its own Boolean-before-Long-Text
    // ordering (the same ordering previously applied across the whole flat list).
    get sections() {
        const itemsBySection = new Map();
        this.responseItems.forEach((item) => {
            if (!itemsBySection.has(item.section)) {
                itemsBySection.set(item.section, []);
            }
            itemsBySection.get(item.section).push(item);
        });

        const orderedSectionNames = [
            ...SECTION_ORDER.filter((name) => itemsBySection.has(name)),
            ...[...itemsBySection.keys()].filter((name) => !SECTION_ORDER.includes(name))
        ];

        return orderedSectionNames.map((sectionName) => ({
            key: sectionName,
            name: sectionName,
            items: [...itemsBySection.get(sectionName)]
                .sort((a, b) => (a.isLongText === b.isLongText ? 0 : a.isLongText ? 1 : -1))
                .map((item, index) => {
                    const isOpen = this.openDropdownItemId === item.Id;
                    const isInvalid = this.attemptedSave && item.isBoolean && item.isRequired && !item.Answer__c;
                    let triggerClass = 'gmr-dd-trigger';
                    if (isOpen) {
                        triggerClass += ' gmr-dd-trigger_open';
                    }
                    if (isInvalid) {
                        triggerClass += ' gmr-dd-trigger_invalid';
                    }
                    return {
                        ...item,
                        rowNumber: index + 1,
                        answerLabel: item.Answer__c || 'Select Yes or No',
                        answerLabelClass: item.Answer__c
                            ? 'gmr-dd-trigger-label'
                            : 'gmr-dd-trigger-label gmr-dd-placeholder',
                        isDropdownOpen: isOpen,
                        isAnswerInvalid: isInvalid,
                        answerTriggerClass: triggerClass,
                        answerMenuOptions: this.yesNoOptions.map((opt) => ({
                            ...opt,
                            itemClass: opt.value === item.Answer__c ? 'gmr-dd-item gmr-dd-item_selected' : 'gmr-dd-item'
                        }))
                    };
                })
        }));
    }

    get resolvedRecordId() {
        return this.recordId || this.pageRecordId;
    }

    @wire(CurrentPageReference)
    wiredPageReference(currentPageReference) {
        if (currentPageReference) {
            this.pageRecordId =
                currentPageReference.attributes?.recordId ||
                currentPageReference.state?.recordId ||
                currentPageReference.state?.c__recordId;
            this.tryLoad();
        }
    }

    tryLoad() {
        if (this.hasLoaded || !this.resolvedRecordId) {
            return;
        }
        this.hasLoaded = true;
        this.loadResponseItems();
    }

    connectedCallback() {
        this.tryLoad();
        this._handleWindowClick = () => {
            this.openDropdownItemId = null;
        };
        window.addEventListener('click', this._handleWindowClick);
    }

    disconnectedCallback() {
        window.removeEventListener('click', this._handleWindowClick);
    }

    async loadResponseItems() {
        const proposalId = this.resolvedRecordId;
        if (!proposalId) {
            return;
        }

        this.isLoading = true;
        try {
            const wrapper = await getGrantTeamResponseItems({ proposalId });
            this.responseId = wrapper?.responseId;
            this.isSubmitted = !!wrapper?.isSubmitted;
            this.responseItems = (wrapper?.items || [])
                .map((item) => ({
                    ...item,
                    section: item.Eligibility_Check_List__r?.Section__c || UNSECTIONED_LABEL,
                    isBoolean: item.Type__c === 'Boolean',
                    isLongText: item.Type__c === 'Long Text',
                    isRequired: item.Type__c !== 'Long Text' && !this.isSubmitted,
                    isDisabled: this.isSubmitted,
                    displayQuestion:
                        item.Display_Question__c ||
                        (typeof item.Question__c === 'string' ? item.Question__c : null) ||
                        item.Name
                }))
                .map((item) => ({
                    ...item,
                    isAnswered: !!item.Answer__c,
                    statusClass: item.Answer__c ? 'gmr-row-status gmr-row-status-filled' : 'gmr-row-status'
                }));
        } catch (error) {
            this.responseItems = [];
            this.showToast('Error', this.reduceErrors(error), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    handleInputChange(event) {
        if (this.isSubmitted) {
            return;
        }
        const id = event.currentTarget.dataset.id;
        const value =
            event.detail && event.detail.value !== undefined
                ? event.detail.value
                : event.target.value;

        this.responseItems = this.responseItems.map((item) =>
            item.Id === id
                ? {
                      ...item,
                      Answer__c: value,
                      isAnswered: !!value,
                      statusClass: value ? 'gmr-row-status gmr-row-status-filled' : 'gmr-row-status'
                  }
                : item
        );

        const field = event.currentTarget;
        field.setCustomValidity(field.required && !value ? 'This response is required.' : '');
        field.reportValidity();
    }

    handleToggleAnswerDropdown(event) {
        event.stopPropagation();
        if (this.isSubmitted) {
            return;
        }
        const id = event.currentTarget.dataset.id;
        this.openDropdownItemId = this.openDropdownItemId === id ? null : id;
    }

    handleSelectAnswer(event) {
        event.stopPropagation();
        const id = event.currentTarget.dataset.id;
        const value = event.currentTarget.dataset.value;

        this.responseItems = this.responseItems.map((item) =>
            item.Id === id
                ? {
                      ...item,
                      Answer__c: value,
                      isAnswered: !!value,
                      statusClass: value ? 'gmr-row-status gmr-row-status-filled' : 'gmr-row-status'
                  }
                : item
        );
        this.openDropdownItemId = null;
    }

    async handleSave() {
        if (this.isSubmitted || !this.responseItems || this.responseItems.length === 0) {
            return;
        }

        if (!this.validateAllAnswered()) {
            this.attemptedSave = true;
            this.showToast('Error', 'Please answer all the questions before saving.', 'error');
            return;
        }
        this.attemptedSave = false;

        this.isSaving = true;
        try {
            await saveGrantTeamResponseItems({
                items: this.responseItems,
                responseId: this.responseId,
                proposalId: this.resolvedRecordId
            });
            this.showToast('Success', 'Grant team response items saved.', 'success');
            this.dispatchEvent(new CustomEvent('close'));
        } catch (error) {
            this.showToast('Error', this.reduceErrors(error), 'error');
        } finally {
            this.isSaving = false;
        }
    }

    validateAllAnswered() {
        let allValid = true;

        // Boolean items use the custom dropdown (not a native field), so their requiredness is
        // checked straight off the data model instead of via reportValidity/checkValidity.
        this.responseItems.forEach((item) => {
            if (item.isBoolean && item.isRequired && !item.Answer__c) {
                allValid = false;
            }
        });

        const textFields = this.template.querySelectorAll('lightning-textarea');
        textFields.forEach((field) => {
            field.setCustomValidity('');
            if (field.required && !field.value) {
                field.setCustomValidity('This response is required.');
            }
            field.reportValidity();
            if (!field.checkValidity()) {
                allValid = false;
            }
        });

        return allValid;
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    handleRejectClick() {
        this.rejectionReason = '';
        this.showRejectionPanel = true;
    }

    handleCancelRejection() {
        this.showRejectionPanel = false;
        this.rejectionReason = '';
    }

    handleRejectionReasonChange(event) {
        this.rejectionReason = event.target.value;
    }

    async handleConfirmRejection() {
        if (!this.rejectionReason || !this.rejectionReason.trim()) {
            this.showToast('Error', 'Reason for Rejection is required.', 'error');
            return;
        }

        this.isRejecting = true;
        try {
            await rejectGrantsTeamResponse({
                responseId: this.responseId,
                proposalId: this.resolvedRecordId,
                reasonForRejection: this.rejectionReason
            });
            this.showToast('Success', 'Application rejected.', 'success');
            this.dispatchEvent(new CustomEvent('close'));
        } catch (error) {
            this.showToast('Error', this.reduceErrors(error), 'error');
        } finally {
            this.isRejecting = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    reduceErrors(error) {
        let message = 'Unknown error';
        if (error && error.body && error.body.message) {
            message = error.body.message;
        } else if (error && error.message) {
            message = error.message;
        }
        return message;
    }
}