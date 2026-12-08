import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CurrentPageReference } from 'lightning/navigation';
import getGrantTeamResponseItems from '@salesforce/apex/GrantTeamResponseItemsV2Controller.getGrantTeamResponseItems';
import saveGrantTeamResponseItems from '@salesforce/apex/GrantTeamResponseItemsV2Controller.saveGrantTeamResponseItems';
import saveDraftGrantTeamResponseItems from '@salesforce/apex/GrantTeamResponseItemsV2Controller.saveDraftGrantTeamResponseItems';
import rejectGrantsTeamResponse from '@salesforce/apex/GrantTeamResponseItemsV2Controller.rejectGrantsTeamResponse';
import bulkMoveToCommitteeReview from '@salesforce/apex/CollaborativeApplicationsController.bulkMoveToCommitteeReview';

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

export default class CollaborativeGrantsResponseItems extends LightningElement {
    @api recordId;
    // Set by the host (Assigned Schemes tab only) to show the Save Draft button.
    @api showSaveDraft = false;
    // Fellowship Applications > Eligibility Check > Eligible by Both GTs / Eligible by Me: shows only the questions of the
    // second page (everything after the Pre-check) and a Cancel / Reject / Move to Committee Review footer.
    @api peerMode = false;
    // Set by the host when the proposal is Eligible and can be moved (same rules as the bulk Move to Committee Review button).
    @api canMoveToPeer = false;
    isMovingToPeer = false;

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
    // true when the open dropdown has no room below it (last / only question) and must open upwards instead
    openDropdownUp = false;
    attemptedSave = false;

    // Pre-check gate: the "0. Pre-check" (conflict of interest) section is answered on its own first
    // screen. 'Yes' (no conflict) -> Next opens the remaining sections. 'No' -> the response can be
    // submitted straight away as a 'Conflict' (no other section is required). isConflict comes from
    // the server for an already submitted conflict.
    isConflict = false;
    step = 'precheck'; // 'precheck' | 'main'

    isPrecheckSectionName(name) {
        const s = (name || '').trim().toLowerCase();
        return s.startsWith('0.') || s.replace(/[-\s]/g, '').includes('precheck');
    }

    get precheckItems() {
        return this.responseItems.filter((item) => item.isPrecheck);
    }

    get hasPrecheck() {
        return this.precheckItems.length > 0;
    }

    // 'No' when any Pre-check question is answered No, 'Yes' when all are answered Yes, else null.
    get precheckAnswer() {
        const items = this.precheckItems;
        if (items.some((item) => item.Answer__c === 'No')) {
            return 'No';
        }
        if (items.length > 0 && items.every((item) => item.Answer__c === 'Yes')) {
            return 'Yes';
        }
        return null;
    }

    // Without a Pre-check section, or once submitted without a conflict, every section is shown in
    // one view exactly as before.
    get showAllSections() {
        if (this.peerMode) {
            return false;
        }
        return !this.hasPrecheck || (this.isSubmitted && !this.isConflict);
    }

    get isPrecheckStep() {
        return !this.showAllSections && (this.isConflict || this.step === 'precheck');
    }

    get isMainStep() {
        return !this.showAllSections && !this.isPrecheckStep;
    }

    get visibleSections() {
        if (this.peerMode) {
            return this.sections.filter((section) => !this.isPrecheckSectionName(section.name));
        }
        if (this.showAllSections) {
            return this.sections;
        }
        return this.sections.filter((section) => this.isPrecheckSectionName(section.name) === this.isPrecheckStep);
    }

    get showNextButton() {
        return !this.peerMode && this.isPrecheckStep && !this.isSubmitted && this.precheckAnswer === 'Yes';
    }

    get showBackButton() {
        return !this.peerMode && this.isMainStep;
    }

    get showConflictNote() {
        return !this.peerMode && this.isPrecheckStep && this.precheckAnswer === 'No';
    }

    get showSaveButton() {
        return !this.peerMode && !this.isPrecheckStep || this.precheckAnswer === 'No';
    }

    handleNext() {
        this.attemptedSave = false;
        this.step = 'main';
        this.scrollToTop();
    }

    handleBack() {
        this.step = 'precheck';
        this.scrollToTop();
    }

    scrollToTop() {
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        requestAnimationFrame(() => {
            const area = this.template.querySelector('.gmr-scroll-area');
            if (area) {
                area.scrollTop = 0;
            }
        });
    }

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
                        answerMenuClass: isOpen && this.openDropdownUp ? 'gmr-dd-menu gmr-dd-menu_up' : 'gmr-dd-menu',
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
            this.isConflict = !!wrapper?.isConflict;
            this.step = 'precheck';
            this.responseItems = (wrapper?.items || [])
                .map((item) => {
                    const checklist = item.Eligibility_Check_List__r;
                    const isPicklist = item.Type__c === 'Picklist';
                    return {
                        ...item,
                        section: checklist?.Section__c || UNSECTIONED_LABEL,
                        sortOrder: checklist?.Sort_Order__c,
                        isPrecheck: this.isPrecheckSectionName(checklist?.Section__c),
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
        if (this.openDropdownItemId === id) {
            this.openDropdownItemId = null;
            return;
        }
        this.openDropdownUp = this.shouldOpenUp(event.currentTarget, id);
        this.openDropdownItemId = id;
    }

    // The menu is clipped by the scroll area, so a dropdown near the bottom (last question, or the only one) would be
    // hidden below it. When there is not enough room below the trigger and more room above, open it upwards.
    shouldOpenUp(trigger, itemId) {
        const area = this.template.querySelector('.gmr-scroll-area');
        if (!area || !trigger) {
            return false;
        }
        const item = this.responseItems.find((i) => i.Id === itemId);
        const optionCount = item ? (item.isPicklist ? item.responseOptions.length : this.yesNoOptions.length) : 2;
        const menuHeight = Math.min(200, optionCount * 38 + 14);
        const t = trigger.getBoundingClientRect();
        const a = area.getBoundingClientRect();
        const spaceBelow = a.bottom - t.bottom;
        const spaceAbove = t.top - a.top;
        return spaceBelow < menuHeight + 8 && spaceAbove > spaceBelow;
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

        // A conflict ('No' on the Pre-check) is submitted without the other sections' validation.
        const isConflictSubmit = this.isPrecheckStep && this.precheckAnswer === 'No';
        if (!isConflictSubmit && !this.validateAllAnswered()) {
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
                responseId: this.responseId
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
        return !this.peerMode && this.showSaveDraft && !this.isSubmitted;
    }

    get isSaveDisabled() {
        return this.isSaving || this.isSavingDraft || this.isSubmitted;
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

    // Only shown once every Grants Team member has submitted and the logged-in member's own verdict is Eligible
    // (the host computes this and passes canMoveToPeer).
    get showMoveToPeerButton() {
        return this.peerMode && this.canMoveToPeer;
    }

    get isMoveToPeerDisabled() {
        return this.isMovingToPeer || this.isRejecting;
    }

    // Same move as the bulk "Move to Committee Review" button on the FA Eligibility > Eligible by Both GTs sub-tab, for this one proposal.
    async handleMoveToPeerReview() {
        this.isMovingToPeer = true;
        try {
            const result = await bulkMoveToCommitteeReview({ proposalIds: [this.resolvedRecordId] });
            if (result.movedCount > 0) {
                this.showToast('Success', 'The proposal has been moved to Committee Review.', 'success');
                this.dispatchEvent(new CustomEvent('close'));
            } else {
                this.showToast('Not moved', (result.errors || []).join(' | '), 'error');
            }
        } catch (error) {
            this.showToast('Error', this.reduceErrors(error), 'error');
        } finally {
            this.isMovingToPeer = false;
        }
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