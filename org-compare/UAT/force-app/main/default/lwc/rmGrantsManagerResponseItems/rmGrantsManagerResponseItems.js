import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CurrentPageReference } from 'lightning/navigation';
import getGrantTeamResponseItems from '@salesforce/apex/RMGrantTeamResponseItemsController.getGrantTeamResponseItems';
import saveGrantTeamResponseItems from '@salesforce/apex/RMGrantTeamResponseItemsController.saveGrantTeamResponseItems';
import saveDraftGrantTeamResponseItems from '@salesforce/apex/RMGrantTeamResponseItemsController.saveDraftGrantTeamResponseItems';
import rejectGrantsTeamResponse from '@salesforce/apex/RMGrantTeamResponseItemsController.rejectGrantsTeamResponse';

// Legacy fellowship-scheme Section__c values (Applicant, Proposal, etc.) don't carry an
// ordinal prefix, so they still need this explicit order. Newer section names (Collaborative
// Grants: "0. Pre-check", "A. Team and institutions", ... "H. ...") already sort correctly as
// plain strings, so any section not in this list falls back to alphabetical - no list
// maintenance needed as new schemes/sections are added, as long as they're named that way.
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

export default class RmGrantsManagerResponseItems extends LightningElement {
    @api recordId;
    // Set by the host (Assigned Schemes tab only) to show the Save Draft button.
    @api showSaveDraft = false;

    responseItems = [];
    isLoading = false;
    isSaving = false;
    isSavingDraft = false;
    hasLoaded = false;
    pageRecordId;
    responseId;
    isSubmitted = false;

    // Reject reveal panel state - independent of isSubmitted (a Grants Team Member can reject
    // whether or not their checklist answers were already saved).
    showRejectionPanel = false;
    rejectionReason = '';
    isRejecting = false;

    // Custom pill-style dropdown state (Boolean Yes/No and Picklist both use this, not a native
    // combobox, to match the rest of the app's dropdown styling). Only one row's dropdown can be
    // open at a time.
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

    // Response_Options__c is semicolon-delimited (e.g. "Yes;No;NA") - comma is kept as a
    // fallback only in case a question is ever entered without migrating to semicolons.
    parseResponseOptions(rawOptions) {
        if (!rawOptions) {
            return [];
        }
        const delimiter = rawOptions.includes(';') ? ';' : ',';
        return rawOptions
            .split(delimiter)
            .map((opt) => opt.trim())
            .filter((opt) => opt.length > 0)
            .map((opt) => ({ label: opt, value: opt }));
    }

    // Groups the flat responseItems list into Section__c sections (SECTION_ORDER first, then any
    // remaining section names alphabetically), each with its own 1-based numbering (restarts per
    // section) ordered by Sort_Order__c (items without one keep their original order, after the
    // ones that have it).
    get sections() {
        const itemsBySection = new Map();
        this.responseItems.forEach((item) => {
            if (!itemsBySection.has(item.section)) {
                itemsBySection.set(item.section, []);
            }
            itemsBySection.get(item.section).push(item);
        });

        const remainingSectionNames = [...itemsBySection.keys()]
            .filter((name) => !SECTION_ORDER.includes(name))
            .sort((a, b) => a.localeCompare(b));
        const orderedSectionNames = [
            ...SECTION_ORDER.filter((name) => itemsBySection.has(name)),
            ...remainingSectionNames
        ];

        return orderedSectionNames.map((sectionName) => ({
            key: sectionName,
            name: sectionName,
            items: [...itemsBySection.get(sectionName)]
                .sort((a, b) => {
                    const aOrder = a.sortOrder ?? Number.MAX_SAFE_INTEGER;
                    const bOrder = b.sortOrder ?? Number.MAX_SAFE_INTEGER;
                    if (aOrder !== bOrder) {
                        return aOrder - bOrder;
                    }
                    // Fallback for items with no Sort_Order__c (e.g. existing fellowship-scheme
                    // data): keep the previous Boolean-before-Long-Text grouping.
                    return a.isLongText === b.isLongText ? 0 : a.isLongText ? 1 : -1;
                })
                .map((item, index) => {
                    const isOpen = this.openDropdownItemId === item.Id;
                    const isInvalid =
                        this.attemptedSave && item.isDropdownType && item.isRequired && !item.Answer__c;
                    let triggerClass = 'gmr-dd-trigger';
                    if (isOpen) {
                        triggerClass += ' gmr-dd-trigger_open';
                    }
                    if (isInvalid) {
                        triggerClass += ' gmr-dd-trigger_invalid';
                    }
                    const options = item.isPicklist ? item.responseOptions : this.yesNoOptions;
                    return {
                        ...item,
                        rowNumber: index + 1,
                        answerLabel: item.Answer__c || (item.isPicklist ? 'Select an option' : 'Select Yes or No'),
                        answerLabelClass: item.Answer__c
                            ? 'gmr-dd-trigger-label'
                            : 'gmr-dd-trigger-label gmr-dd-placeholder',
                        isDropdownOpen: isOpen,
                        isAnswerInvalid: isInvalid,
                        answerTriggerClass: triggerClass,
                        answerMenuOptions: options.map((opt) => ({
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
                .map((item) => {
                    const checklist = item.Eligibility_Check_List__r;
                    const isPicklist = item.Type__c === 'Picklist';
                    return {
                        ...item,
                        section: checklist?.Section__c || UNSECTIONED_LABEL,
                        sortOrder: checklist?.Sort_Order__c,
                        isBoolean: item.Type__c === 'Boolean',
                        isLongText: item.Type__c === 'Long Text',
                        isPicklist,
                        isDropdownType: item.Type__c === 'Boolean' || isPicklist,
                        responseOptions: isPicklist ? this.parseResponseOptions(checklist?.Response_Options__c) : [],
                        // Is_Mandatory__c (set per question on Eligibility_Check_List__c) is the
                        // single source of truth for requiredness here, regardless of Type__c -
                        // a Long Text question can be mandatory just as much as a Boolean one.
                        isRequired: !!checklist?.Is_Mandatory__c && !this.isSubmitted,
                        isDisabled: this.isSubmitted,
                        displayQuestion:
                            item.Display_Question__c ||
                            (typeof item.Question__c === 'string' ? item.Question__c : null) ||
                            item.Name
                    };
                })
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
            this.showToast('Error', 'Please answer all the required questions before saving.', 'error');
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

    // Saves the answers entered so far (no required-question validation) and marks the
    // Grants Team Response as Draft; reopening the modal reloads these saved answers.
    async handleSaveDraft() {
        if (this.isSubmitted || !this.responseItems || this.responseItems.length === 0) {
            return;
        }
        this.isSavingDraft = true;
        try {
            await saveDraftGrantTeamResponseItems({
                items: this.responseItems,
                responseId: this.responseId,
                proposalId: this.resolvedRecordId
            });
            this.showToast('Success', 'Draft saved.', 'success');
            this.dispatchEvent(new CustomEvent('close'));
        } catch (error) {
            this.showToast('Error', this.reduceErrors(error), 'error');
        } finally {
            this.isSavingDraft = false;
        }
    }

    get showSaveDraftButton() {
        return this.showSaveDraft && !this.isSubmitted;
    }

    get isSaveDisabled() {
        return this.isSaving || this.isSavingDraft;
    }

    validateAllAnswered() {
        let allValid = true;

        // Boolean/Picklist items use the custom dropdown (not a native field), so their
        // requiredness is checked straight off the data model instead of via
        // reportValidity/checkValidity.
        this.responseItems.forEach((item) => {
            if (item.isDropdownType && item.isRequired && !item.Answer__c) {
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
            this.showToast('Success', 'Your rejection has been recorded.', 'success');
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