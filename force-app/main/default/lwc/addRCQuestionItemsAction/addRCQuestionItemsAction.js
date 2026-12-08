import { LightningElement, wire, api } from 'lwc';
import { CloseActionScreenEvent } from 'lightning/actions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CurrentPageReference } from 'lightning/navigation';

import getYearlySchemeInfo from '@salesforce/apex/AddRCQuestionItemsController.getYearlySchemeInfo';
import getQuestionsBySchemeItem from '@salesforce/apex/AddRCQuestionItemsController.getQuestionsBySchemeItem';
import saveQuestionItems from '@salesforce/apex/AddRCQuestionItemsController.saveQuestionItems';

export default class AddRCQuestionItemsAction extends LightningElement {

    @api recordId;
    schemeInfo;

    questionRecords = [];
    selectAll = false;

    isLoading = true;
    isSaving = false;
    hasResizedModal = false;
    hasLoaded = false;

    // Quick Actions do not auto-inject @api recordId; resolve it from the
    // page reference state, same pattern as addSchemeQuestionItemsAction.
    @wire(CurrentPageReference)
    getStateParameters(currentPageReference) {
        if (!this.recordId && currentPageReference) {
            const fromAttributes = currentPageReference.attributes?.recordId;
            const fromState = currentPageReference.state?.recordId;
            const fromStateC = currentPageReference.state?.c__recordId;
            this.recordId = fromAttributes || fromState || fromStateC;
        }

        if (this.recordId && !this.hasLoaded) {
            this.hasLoaded = true;
            this.loadData();
        }
    }

    connectedCallback() {
        if (this.recordId && !this.hasLoaded) {
            this.hasLoaded = true;
            this.loadData();
        }
    }

    async loadData() {
        if (!this.recordId) {
            return;
        }
        this.isLoading = true;
        try {
            const info = await getYearlySchemeInfo({ recordId: this.recordId });
            this.schemeInfo = info;

            const questions = await getQuestionsBySchemeItem({ schemeItemId: info.Scheme_Items__c });

            this.questionRecords = questions.map((q) => ({
                Id: q.Id,
                Name: q.Name,
                selected: false,
                Question__c: q.Question__c,
                Required__c: q.Required__c,
                Section_Name__c: q.Section_Name__c,
                Section_Number__c: q.Section_Number__c,
                Status__c: q.Status__c,
                Type__c: q.Type__c,
                Sub_Scheme__c: q.Sub_Scheme__c
            }));

            this.selectAll = false;
        } catch (error) {
            this.showToast('Error', this.getErrorMessage(error), 'error');
        } finally {
            this.isLoading = false;
        }
    }

    get noSchemeItem() {
        return this.schemeInfo && !this.schemeInfo.Scheme_Items__c;
    }

    get noQuestionRecords() {
        return !this.questionRecords.length;
    }

    get questionsTabLabel() {
        return `Peer Reviewer & Committee Questions (${this.questionRecords.length})`;
    }

    handleSelectAll(event) {
        const checked = event.target.checked;
        this.selectAll = checked;
        this.questionRecords = this.questionRecords.map((row) => ({ ...row, selected: checked }));
    }

    handleRowToggle(event) {
        const id = event.target.dataset.id;
        const checked = event.target.checked;
        this.questionRecords = this.questionRecords.map((row) =>
            row.Id === id ? { ...row, selected: checked } : row
        );
        this.selectAll = this.questionRecords.length > 0 && this.questionRecords.every((row) => row.selected);
    }

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    async handleSave() {
        const payload = this.questionRecords
            .filter((r) => r.selected)
            .map((r) => ({
                Name: r.Name,
                Question__c: r.Question__c,
                Required__c: r.Required__c,
                Section_Name__c: r.Section_Name__c,
                Section_Number__c: r.Section_Number__c,
                Status__c: r.Status__c,
                Type__c: r.Type__c,
                Sub_Scheme__c: r.Sub_Scheme__c
            }));

        if (!payload.length) {
            this.showToast('Nothing selected', 'Select at least one question to copy.', 'warning');
            return;
        }

        this.isSaving = true;
        try {
            const count = await saveQuestionItems({ questionItemRecords: payload });

            this.showToast('Success', `${count} Peer Reviewer & Committee Question Item(s) created.`, 'success');
            this.dispatchEvent(new CloseActionScreenEvent());

            eval("$A.get('e.force:refreshView').fire();");
        } catch (error) {
            this.showToast('Error', this.getErrorMessage(error), 'error');
        } finally {
            this.isSaving = false;
        }
    }

    getErrorMessage(error) {
        return error && error.body && error.body.message ? error.body.message : 'Unknown error occurred';
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    renderedCallback() {
        // Quick Action screens render inside a fixed-width .slds-modal__container
        // that lives outside this component's shadow DOM (in the parent page),
        // so we widen it directly via the global document the first time we render.
        if (this.hasResizedModal) {
            return;
        }
        const modal = document.querySelector('.slds-modal__container');
        if (modal) {
            modal.style.width = '90vw';
            modal.style.maxWidth = '90vw';
            this.hasResizedModal = true;
        }
    }
}