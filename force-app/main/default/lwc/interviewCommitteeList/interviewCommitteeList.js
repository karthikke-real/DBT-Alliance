import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getObjectInfo, getPicklistValues } from 'lightning/uiObjectInfoApi';
import LightningConfirm from 'lightning/confirm';
import PROPOSAL_COMMITTEE_OBJECT from '@salesforce/schema/Proposal_Committee__c';
import TYPE_FIELD from '@salesforce/schema/Proposal_Committee__c.Type__c';
import getCommitteeRecords from '@salesforce/apex/InterviewCommitteeListController.getCommitteeRecords';
import updateDcmRows from '@salesforce/apex/InterviewCommitteeListController.updateDcmRows';

export default class InterviewCommitteeList extends LightningElement {
    @api recordId;
    // Set by the parent to offer "Add" (committee members), as on the Committee Review tab.
    @api allowAddMember = false;
    showAddMembers = false;

    handleOpenAddMembers() {
        this.showAddMembers = true;
    }

    handleCloseAddMembers() {
        this.showAddMembers = false;
    }

    async handleMembersAdded() {
        this.showAddMembers = false;
        await refreshApex(this.wiredResult);
    }

    records = [];
    isLoading = true;
    error;
    isSaving = false;
    wiredResult;
    dcmEdits = {}; // recordId -> pending I_DCM__c value
    typeOptions = [];
    dcmAssignmentStatus;

    @wire(getObjectInfo, { objectApiName: PROPOSAL_COMMITTEE_OBJECT })
    objectInfo;

    @wire(getPicklistValues, { recordTypeId: '$objectInfo.data.defaultRecordTypeId', fieldApiName: TYPE_FIELD })
    wiredTypePicklist({ data, error }) {
        if (data) {
            this.typeOptions = data.values.map((v) => ({ label: v.label, value: v.value }));
        } else if (error) {
            this.typeOptions = [];
        }
    }

    @wire(getCommitteeRecords, { proposalId: '$recordId' })
    wiredCommitteeRecords(result) {
        this.wiredResult = result;
        this.isLoading = false;
        const { data, error } = result;
        if (data) {
            this.records = data.records || [];
            this.dcmAssignmentStatus = data.dcmAssignmentStatus;
            this.error = undefined;
        } else if (error) {
            this.records = [];
            this.error = error?.body?.message || error?.message || 'Unable to load Proposal Committee records.';
        }
    }

    get hasRecords() {
        return !this.isLoading && !this.error && this.records.length > 0;
    }

    get rows() {
        return this.records.map((rec) => {
            const isDeclined = rec.reviewerResponse === 'Decline';
            let responseRowClass = '';
            if (isDeclined) {
                responseRowClass = 'pcl-row_declined';
            } else if (rec.reviewerResponse === 'Accepted') {
                responseRowClass = 'pcl-row_accepted';
            } else if (rec.reviewerResponse === 'Conditional') {
                responseRowClass = 'pcl-row_conditional';
            }
            return {
                key: rec.id,
                memberName: rec.memberName || '—',
                type: rec.type,
                typeOptions: this.typeOptions,
                status: rec.status || '—',
                committeeReviewer: !!rec.committeeReviewer,
                iDcm: this.dcmEdits[rec.id] !== undefined ? this.dcmEdits[rec.id] : !!rec.iDcm,
                isDcmDisabled: isDeclined || rec.conflictStatus !== 'No Conflict',
                reviewerResponse: rec.reviewerResponse || '—',
                conflictStatus: rec.conflictStatus || '—',
                conflictReason: rec.conflictReason || '—',
                rowClass: responseRowClass || (rec.status === 'Submitted' ? 'pcl-row_submitted' : '')
            };
        });
    }

    get showActions() {
        return !this.isLoading && !this.error;
    }

    get hasChanges() {
        return Object.keys(this.dcmEdits).length > 0;
    }

    get isDcmAssigned() {
        return this.dcmAssignmentStatus === 'Assigned';
    }

    get saveDisabled() {
        return !this.hasChanges || this.isSaving || this.isDcmAssigned;
    }

    handleDcmChange(event) {
        const recordId = event.currentTarget.dataset.id;
        const record = this.records.find((rec) => rec.id === recordId);
        if (!record || record.reviewerResponse === 'Decline' || record.conflictStatus !== 'No Conflict') {
            return;
        }
        const newValue = event.target.checked;
        const edits = { ...this.dcmEdits };
        if (!!record.iDcm === newValue) {
            delete edits[recordId];
        } else {
            edits[recordId] = newValue;
        }
        this.dcmEdits = edits;
    }

    async handleSave() {
        if (!this.hasChanges) {
            return;
        }
        const confirmed = await LightningConfirm.open({
            message: 'Are you sure you want to save the DCM assignment? This cannot be changed once saved.',
            variant: 'header',
            label: 'Confirm Save',
            theme: 'warning'
        });
        if (!confirmed) {
            return;
        }
        this.isSaving = true;
        try {
            const updates = Object.keys(this.dcmEdits).map((id) => ({ id, iDcm: this.dcmEdits[id] }));
            await updateDcmRows({ proposalId: this.recordId, updatesJson: JSON.stringify(updates) });
            this.dcmEdits = {};
            this.dcmAssignmentStatus = 'Assigned';
            await refreshApex(this.wiredResult);
            this.showToast('Success', 'Assign DCM updated.', 'success');
        } catch (e) {
            this.showToast('Error', e?.body?.message || e?.message || 'Unable to save changes.', 'error');
        } finally {
            this.isSaving = false;
        }
    }

    // The host modal (myEligibilityChecks) closes on this event.
    handleCancel() {
        this.dispatchEvent(new CustomEvent('cancel'));
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}