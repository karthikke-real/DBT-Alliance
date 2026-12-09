import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getRecordNotifyChange } from 'lightning/uiRecordApi';
import { CloseActionScreenEvent } from 'lightning/actions';
import scheduleInterview from '@salesforce/apex/ScheduleInterviewController.scheduleInterview';
import getInterviewDetails from '@salesforce/apex/ScheduleInterviewController.getInterviewDetails';
import updateInterview from '@salesforce/apex/ScheduleInterviewController.updateInterview';

const DEFAULT_STATUS = 'Scheduled';

export default class ScheduleInterview extends LightningElement {
    // App Builder / parent configurable labels (Mode A only).
    @api buttonLabel = 'Schedule Interview';
    @api cardTitle = 'Schedule Interview';

    // Mode A (card + button + custom modal) is opt-in. Default (false) renders
    // the form immediately - the shape used by the Record Action.
    @api showLaunchButton = false;

    // recordId is populated automatically on a record page / record action;
    // a parent component can also set it (or proposalId) directly.
    @api recordId;
    @api proposalId;
    // Reschedule mode (inline form only): the form is filled from this Interview and Save updates it.
    @api interviewId;

    existing = {};

    isModalOpen = false;
    isSaving = false;
    errorMessage;
    selectedProposalId;

    // Left undefined on purpose - no default date/time, so the user always picks both explicitly.
    startDateValue;
    startTimeValue;

    connectedCallback() {
        if (this.interviewId) {
            this.loadInterview();
        }
    }

    get isReschedule() {
        return !!this.interviewId;
    }

    get formTitle() {
        return this.isReschedule ? 'Reschedule Interview' : 'Schedule Interview';
    }

    get formSubtitle() {
        return this.isReschedule ? 'Change the date, time or venue of this interview.'
            : 'Set the date, time and status for this interview.';
    }

    // Save stays off until an interview being rescheduled has loaded, so blanks can never overwrite it.
    get isSaveDisabled() {
        return this.isSaving || (this.isReschedule && !this.existing.interviewId);
    }

    async loadInterview() {
        this.isSaving = true;
        try {
            const details = await getInterviewDetails({ interviewId: this.interviewId });
            this.existing = details;
            if (details.startDateTime) {
                // Local date and time, the same way handleSave reads them back.
                const start = new Date(details.startDateTime);
                const pad = (n) => String(n).padStart(2, '0');
                this.startDateValue = `${start.getFullYear()}-${pad(start.getMonth() + 1)}-${pad(start.getDate())}`;
                this.startTimeValue = `${pad(start.getHours())}:${pad(start.getMinutes())}:00.000`;
            }
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isSaving = false;
        }
    }

    // proposalId (explicit) wins, then a picker selection, then the host record.
    get resolvedProposalId() {
        return this.proposalId || this.selectedProposalId || this.recordId;
    }

    // Ask the user to pick a Proposal only when there is no context at all.
    get showProposalPicker() {
        return !this.proposalId && !this.recordId;
    }

    // Public API so a parent component can open the modal programmatically.
    @api
    open() {
        this.showLaunchButton = true;
        this.handleOpen();
    }

    handleOpen() {
        this.errorMessage = undefined;
        this.selectedProposalId = this.proposalId || null;
        this.startDateValue = undefined;
        this.startTimeValue = undefined;
        this.isModalOpen = true;
    }

    handleProposalChange(event) {
        this.selectedProposalId = event.detail.recordId;
    }

    handleStartDateChange(event) {
        this.startDateValue = event.target.value;
        this.validateStartDate();
    }

    handleStartTimeChange(event) {
        this.startTimeValue = event.target.value;
    }

    // Inline field-level validation (red border + message under the Date field, like a native
    // required-field error) - Start Date may not be earlier than today (today itself is fine).
    validateStartDate() {
        const dateInput = this.template.querySelector('lightning-input[type="date"]');
        if (!dateInput) {
            return true;
        }
        const now = new Date();
        const todayValue = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
        const isPastDate = this.startDateValue && this.startDateValue < todayValue;
        dateInput.setCustomValidity(isPastDate ? 'Start Date cannot be earlier than today.' : '');
        dateInput.reportValidity();
        return !isPastDate;
    }

    handleCancel() {
        this.isModalOpen = false;
        this.errorMessage = undefined;
        // Lets a parent wrapping this in its own modal (e.g. myEligibilityChecks'
        // Interview tab) know to close itself - closeQuickAction() alone only does
        // anything inside a native Quick Action panel.
        this.dispatchEvent(new CustomEvent('cancel'));
        this.closeQuickAction();
    }

    async handleSave() {
        this.errorMessage = undefined;

        const proposalId = this.resolvedProposalId;
        if (!proposalId) {
            this.errorMessage = 'Please select a Proposal.';
            return;
        }

        this.validateStartDate();

        const dateTimeInputs = [...this.template.querySelectorAll('lightning-input[type="date"], lightning-input[type="time"]')];
        const inputFields = [...this.template.querySelectorAll('lightning-input-field')];
        let allValid = true;
        [...dateTimeInputs, ...inputFields].forEach((field) => {
            if (!field.reportValidity()) {
                allValid = false;
            }
        });
        // Belt-and-suspenders: lightning-input's required/reportValidity has been observed to not
        // reliably block submission when Time is left blank (Date filled, Time empty), which would
        // otherwise crash below building an invalid Date. Guard explicitly on the actual values.
        if (!this.startDateValue || !this.startTimeValue) {
            this.errorMessage = 'Please enter both Start Date and Start Time.';
            return;
        }

        if (!allValid) {
            return;
        }

        const values = {};
        inputFields.forEach((field) => {
            values[field.fieldName] = field.value;
        });

        // No default date/time is ever pre-filled (see startDateValue/startTimeValue) - the user
        // always picks both explicitly, so Date and Time are read from local state, not a
        // lightning-input-field, and combined into a single ISO datetime ourselves.
        const startDateTime = new Date(`${this.startDateValue}T${this.startTimeValue}`).toISOString();

        // Start Date may not be earlier than today (today itself is fine).
        const todayStart = new Date();
        todayStart.setHours(0, 0, 0, 0);
        if (new Date(startDateTime) < todayStart) {
            this.errorMessage = 'Start Date cannot be earlier than today.';
            return;
        }

        // Passed as flat parameters, not a nested address object - a wrapper Apex type as an
        // @AuraEnabled parameter was silently arriving as all-null server-side.
        const apexParams = {
            proposalId,
            startDateTime,
            endDateTime: values.End_Date_Time__c || null,
            status: values.Status__c || DEFAULT_STATUS,
            online: values.Online__c === true,
            street: values.Street__c || null,
            city: values.City__c || null,
            state: values.State__c || null,
            postalCode: values.Postal_Code__c || null,
            country: values.Country__c || null
        };

        this.isSaving = true;
        try {
            if (this.isReschedule) {
                await this.saveReschedule(apexParams);
                return;
            }
            const result = await scheduleInterview(apexParams);

            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Interview scheduled',
                    message: `Interview created with ${result.evaluationCount} DCM evaluation record(s).`,
                    variant: 'success'
                })
            );

            // Refresh the host record page when we are on one.
            if (this.recordId) {
                getRecordNotifyChange([{ recordId: this.recordId }]);
            }

            // Let a parent component react (e.g. refresh its own data / navigate).
            this.dispatchEvent(
                new CustomEvent('schedulecomplete', {
                    detail: { interviewId: result.interviewId, proposalId }
                })
            );

            this.isModalOpen = false;
            this.closeQuickAction();
        } catch (error) {
            this.errorMessage = this.reduceError(error);
        } finally {
            this.isSaving = false;
        }
    }

    async saveReschedule(params) {
        await updateInterview({
            interviewId: this.interviewId,
            startDateTime: params.startDateTime,
            online: params.online,
            street: params.street,
            city: params.city,
            state: params.state,
            postalCode: params.postalCode,
            country: params.country
        });
        this.dispatchEvent(
            new ShowToastEvent({ title: 'Interview rescheduled', message: 'The interview was updated.', variant: 'success' })
        );
        this.dispatchEvent(
            new CustomEvent('schedulecomplete', { detail: { interviewId: this.interviewId, proposalId: params.proposalId } })
        );
    }

    // Closes the Salesforce-provided Record Action modal. No-op elsewhere.
    closeQuickAction() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    reduceError(error) {
        if (Array.isArray(error?.body)) {
            return error.body.map((e) => e.message).join(', ');
        }
        if (error?.body?.message) {
            return error.body.message;
        }
        if (typeof error?.message === 'string') {
            return error.message;
        }
        return 'An unexpected error occurred. Please try again.';
    }
}