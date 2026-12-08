import { LightningElement, api, wire } from 'lwc';
import { getObjectInfo, getPicklistValues } from 'lightning/uiObjectInfoApi';
import { gql, graphql } from 'lightning/graphql';
import { createRecord, updateRecord, deleteRecord } from 'lightning/uiRecordApi';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';
import QUESTION from '@salesforce/schema/Eligibility_Question__c';
import DATA_TYPE from '@salesforce/schema/Eligibility_Question__c.Data_Type__c';
import APPLIES_TO_ROLE from '@salesforce/schema/Eligibility_Question__c.Applies_To_Role__c';
import { emptyQuestion, prepareQuestion, ruleSummary, errorMessagePreview } from './validation';

const FIELD_NAMES = Object.keys(emptyQuestion());
const QUESTION_QUERY = gql`
    query EligibilityQuestions($yearlySchemeId: ID!) {
        uiapi {
            query {
                Eligibility_Question__c(
                    where: { Yearly_Scheme__c: { eq: $yearlySchemeId } }
                    orderBy: { Display_Order__c: { order: ASC }, Id: { order: ASC } }
                    first: 1999
                ) {
                    edges {
                        node {
                            Id
                            Name { value }
                            Question_Text__c { value }
                            Data_Type__c { value }
                            Applies_To_Role__c { value }
                            Display_Order__c { value }
                            Minimum_Value__c { value }
                            Maximum_Value__c { value }
                            Picklist_Values__c { value }
                            Allowed_Values__c { value }
                            Reference_Date__c { value }
                            Offset_Months__c { value }
                            Eligibility_Error_Message__c { value }
                        }
                    }
                    pageInfo { hasNextPage }
                }
            }
        }
    }
`;
const COLUMNS = [
    { label: 'Order', fieldName: 'Display_Order__c', type: 'number', initialWidth: 85 },
    { label: 'Question', fieldName: 'Question_Text__c', wrapText: true },
    { label: 'Applies to', fieldName: 'Applies_To_Role__c', initialWidth: 140 },
    { label: 'Type', fieldName: 'Data_Type__c', initialWidth: 110 },
    { label: 'Eligibility condition', fieldName: 'summary', wrapText: true },
    { type: 'action', typeAttributes: { rowActions: [] } }
];

function errorMessage(error) {
    const body = error?.body;
    const messages = Array.isArray(body) ? body.map(item => item.message) : [body?.message || error?.message];
    const output = body?.output;
    if (output) {
        messages.push(...(output.errors || []).map(item => item.message));
        Object.values(output.fieldErrors || {}).forEach(items => messages.push(...items.map(item => item.message)));
    }
    return [...new Set(messages.filter(Boolean))].join(' ') || 'Please try again.';
}

export default class EligibilityQuestionConfigurator extends LightningElement {
    @api recordId;
    @wire(getObjectInfo, { objectApiName: QUESTION }) objectInfo;
    @wire(getPicklistValues, { recordTypeId: '$objectInfo.data.defaultRecordTypeId', fieldApiName: DATA_TYPE }) typeValues;

    @wire(getPicklistValues, { recordTypeId: '$objectInfo.data.defaultRecordTypeId', fieldApiName: APPLIES_TO_ROLE }) roleValues;

    rows = [];
    listResult;
    listError = '';
    loading = true;
    busy = false;
    editorOpen = false;
    editingId;
    draft = emptyQuestion();
    formError = '';

    get questionQuery() { return this.recordId ? QUESTION_QUERY : undefined; }
    get questionVariables() { return { yearlySchemeId: this.recordId }; }

    @wire(graphql, { query: '$questionQuery', variables: '$questionVariables' })
    questions(result) {
        this.listResult = result;
        if (result.errors?.length) {
            this.listError = result.errors.map(error => error.message).join(' ');
            this.loading = false;
        } else if (result.data) {
            const collection = result.data.uiapi.query.Eligibility_Question__c;
            this.rows = collection.edges.map(({ node }) => {
                const row = { Id: node.Id };
                ['Name', ...FIELD_NAMES].forEach(name => { row[name] = node[name]?.value ?? null; });
                row.Applies_To_Role__c = row.Applies_To_Role__c || 'All PIs';
                return { ...row, summary: ruleSummary(row) };
            });
            this.listError = collection.pageInfo.hasNextPage
                ? 'This scheme exceeds the supported limit of 1999 questions. The list is incomplete.' : '';
            this.loading = false;
        }
    }

    async refreshQuestions() {
        if (!this.listResult?.refresh) throw new Error('Questions are still loading. Please try again.');
        // refresh() re-runs the query, including additions and deletions, and
        // resolves after the wire receives fresh data. Do not use refreshApex
        // with a UI API related-list wire result.
        await this.listResult.refresh();
        if (this.listError) throw new Error(this.listError);
    }

    get columns() {
        const actions = [];
        if (this.objectInfo.data?.updateable) actions.push({ label: 'Edit', name: 'edit' });
        if (this.objectInfo.data?.deletable) actions.push({ label: 'Delete', name: 'delete' });
        return actions.length ? COLUMNS.map(column => column.type === 'action' ? { ...column, typeAttributes: { rowActions: actions } } : column) : COLUMNS.filter(column => column.type !== 'action');
    }
    get canCreate() { return this.objectInfo.data?.createable === true; }
    get newDisabled() { return this.busy || this.loading || Boolean(this.listError) || this.editorOpen; }
    get showEmpty() { return !this.loading && !this.listError && !this.rows.length; }
    get hasRows() { return this.rows.length > 0; }
    get editorTitle() { return this.editingId ? 'Edit eligibility question' : 'New eligibility question'; }
    get isNumber() { return this.draft.Data_Type__c === 'Number'; }
    get isDate() { return this.draft.Data_Type__c === 'Date'; }
    get isPicklist() { return this.draft.Data_Type__c === 'Picklist'; }
    get isBoolean() { return this.draft.Data_Type__c === 'Boolean'; }
    get needsAcceptedValues() { return this.isPicklist || this.isBoolean; }
    get messagePreview() { return errorMessagePreview(this.draft); }
    get messageHelp() {
        if (this.isNumber) return 'Use {{minimum}} and {{maximum}} for the configured limits. For a range, describe both limits in the message.';
        if (this.isDate) return 'Use {{date}} for Reference Date + Offset Months (DD/MM/YYYY). Also available: {{referenceDate}} and {{offsetMonths}}.';
        if (this.needsAcceptedValues) return 'Use {{allowedValues}} for the accepted answers separated by commas.';
        return 'Select a data type to see its supported placeholders.';
    }
    get typeOptions() { return this.typeValues.data?.values || []; }
    get roleOptions() { return this.roleValues.data?.values || []; }
    get metadataError() { return this.objectInfo.error || this.typeValues.error || this.roleValues.error ? errorMessage(this.objectInfo.error || this.typeValues.error || this.roleValues.error) : ''; }
    get tableDisabled() { return this.busy || this.editorOpen; }
    get tableClass() { return this.tableDisabled ? 'table-container table-disabled' : 'table-container'; }

    handleNew() {
        this.editingId = undefined;
        const orders = this.rows.map(row => Number(row.Display_Order__c) || 0);
        this.draft = { ...emptyQuestion(), Display_Order__c: Math.min(99999, Math.max(0, ...orders) + 1) };
        this.formError = '';
        this.editorOpen = true;
    }
    handleChange(event) {
        const name = event.target.dataset.field;
        const value = event.detail?.value ?? event.target.value;
        this.draft = { ...this.draft, [name]: value };
        this.formError = '';
    }
    handleCancel() {
        if (this.busy) return;
        this.editorOpen = false;
        this.formError = '';
    }
    async handleRefresh() {
        if (this.busy) return;
        this.busy = true;
        try { await this.refreshQuestions(); }
        catch (error) { this.listError = errorMessage(error); }
        finally { this.busy = false; }
    }
    async handleRowAction(event) {
        if (this.busy || this.editorOpen) return;
        const { row, action } = event.detail;
        if (action.name === 'edit') {
            this.editingId = row.Id;
            this.draft = emptyQuestion();
            FIELD_NAMES.forEach(name => { this.draft[name] = row[name] ?? emptyQuestion()[name]; });
            this.formError = '';
            this.editorOpen = true;
        } else if (action.name === 'delete') {
            this.busy = true;
            try {
                const confirmed = await LightningConfirm.open({
                    label: 'Delete eligibility question?', theme: 'warning',
                    message: 'Delete "' + row.Question_Text__c + '"? This removes the question from this scheme. Existing references or Salesforce restrictions may prevent deletion.'
                });
                if (!confirmed) return;
                await deleteRecord(row.Id);
                this.toast('Question deleted', 'The question was removed from this Yearly Scheme.', 'success');
                try { await this.refreshQuestions(); }
                catch (error) { this.listError = 'Deleted, but the list could not refresh. ' + errorMessage(error); }
            } catch (error) { this.toast('Could not delete question', errorMessage(error), 'error'); }
            finally { this.busy = false; }
        }
    }
    async handleSave() {
        if (this.busy) return;
        const inputs = [...this.template.querySelectorAll('lightning-input, lightning-textarea, lightning-combobox')];
        const validInputs = inputs.map(input => input.reportValidity()).every(Boolean);
        const { fields, errors } = prepareQuestion(this.draft, this.recordId);
        if (this.rows.some(row => row.Id !== this.editingId && Number(row.Display_Order__c) === fields.Display_Order__c)) errors.push('Another question already uses this display order. Choose a different order.');
        if (!validInputs || errors.length) {
            this.formError = errors.join(' ') || 'Complete the highlighted fields.';
            return;
        }
        this.busy = true;
        this.formError = '';
        try {
            if (this.editingId) {
                // Master-detail parent is fixed; do not request reparenting on edit.
                delete fields.Yearly_Scheme__c;
                await updateRecord({ fields: { ...fields, Id: this.editingId } });
            } else {
                // Let LDS choose the user's default record type. Do not send a
                // synthetic master RecordTypeId on objects without record types.
                await createRecord({ apiName: QUESTION.objectApiName, fields });
            }
            this.editorOpen = false;
            this.toast('Question saved', 'Eligibility configuration updated.', 'success');
            try { await this.refreshQuestions(); }
            catch (error) { this.listError = 'Saved, but the list could not refresh. ' + errorMessage(error); }
        } catch (error) { this.formError = errorMessage(error); }
        finally { this.busy = false; }
    }
    toast(title, message, variant) { this.dispatchEvent(new ShowToastEvent({ title, message, variant })); }
}