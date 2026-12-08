import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getInterviews from '@salesforce/apex/InterviewHistoryController.getInterviews';
import cancelInterview from '@salesforce/apex/ScheduleInterviewController.cancelInterview';

const CHANGEABLE_STATUSES = ['Upcoming', 'Scheduled'];

const STATUS_CLASS = {
    Cancelled: 'ihv-badge ihv-badge_cancelled',
    Submitted: 'ihv-badge ihv-badge_submitted',
    'In Progress': 'ihv-badge ihv-badge_progress',
    Upcoming: 'ihv-badge ihv-badge_upcoming'
};

function formatDateTime(value) {
    if (!value) {
        return '—';
    }
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) {
        return '—';
    }
    return date.toLocaleString(undefined, {
        day: '2-digit',
        month: 'short',
        year: 'numeric',
        hour: '2-digit',
        minute: '2-digit'
    });
}

export default class InterviewHistoryView extends LightningElement {
    _recordId;
    data = [];
    isLoading = true;
    error;
    expandedKeys = new Set();
    showForm = false;
    editingInterviewId;
    confirmingCancelId;
    isCancelling = false;

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        if (value) {
            this.load(value);
        }
    }

    async load(proposalId) {
        this.isLoading = true;
        this.error = undefined;
        try {
            this.data = await getInterviews({ proposalId });
        } catch (error) {
            this.data = [];
            this.error = (error && error.body && error.body.message) || (error && error.message) || 'Unable to load interviews.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasRows() {
        return !this.isLoading && !this.error && this.data.length > 0;
    }

    get rows() {
        return this.data.map((row) => {
            const addressLines = [];
            if (row.street) {
                addressLines.push({ label: 'Street', value: row.street });
            }
            if (row.city) {
                addressLines.push({ label: 'City', value: row.city });
            }
            if (row.state) {
                addressLines.push({ label: 'State', value: row.state });
            }
            if (row.postalCode) {
                addressLines.push({ label: 'Postal Code', value: row.postalCode });
            }
            if (row.country) {
                addressLines.push({ label: 'Country', value: row.country });
            }
            return {
                key: row.id,
                statusLabel: row.status || '—',
                statusClass: STATUS_CLASS[row.status] || 'ihv-badge ihv-badge_upcoming',
                startLabel: formatDateTime(row.startDateTime),
                cityLabel: row.city || '—',
                onlineLabel: row.online ? 'Yes' : 'No',
                addressLines,
                hasAddress: addressLines.length > 0,
                showAddress: this.expandedKeys.has(row.id),
                canChange: CHANGEABLE_STATUSES.includes(row.status),
                confirmingCancel: this.confirmingCancelId === row.id
            };
        });
    }

    handleToggleAddress(event) {
        const key = event.currentTarget.dataset.key;
        const expandedKeys = new Set(this.expandedKeys);
        if (expandedKeys.has(key)) {
            expandedKeys.delete(key);
        } else {
            expandedKeys.add(key);
        }
        this.expandedKeys = expandedKeys;
    }

    handleAskCancel(event) {
        this.confirmingCancelId = event.currentTarget.dataset.key;
    }

    handleDismissCancel() {
        this.confirmingCancelId = undefined;
    }

    async handleConfirmCancel(event) {
        const interviewId = event.currentTarget.dataset.key;
        this.isCancelling = true;
        try {
            await cancelInterview({ interviewId });
            this.toast('Interview cancelled', 'The interview was marked Cancelled.', 'success');
            this.confirmingCancelId = undefined;
            await this.reloadAfterChange();
        } catch (error) {
            this.toast('Unable to cancel', error?.body?.message || error?.message, 'error');
        } finally {
            this.isCancelling = false;
        }
    }

    handleReschedule(event) {
        this.confirmingCancelId = undefined;
        this.editingInterviewId = event.currentTarget.dataset.key;
        this.showForm = true;
    }

    handleScheduleNew() {
        this.confirmingCancelId = undefined;
        this.editingInterviewId = undefined;
        this.showForm = true;
    }

    handleFormClosed() {
        this.showForm = false;
        this.editingInterviewId = undefined;
    }

    async handleFormSaved() {
        this.handleFormClosed();
        await this.reloadAfterChange();
    }

    // Reloads this list and tells the page behind the popup to refresh its own rows.
    async reloadAfterChange() {
        this.dispatchEvent(new CustomEvent('interviewchange'));
        await this.load(this._recordId);
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}