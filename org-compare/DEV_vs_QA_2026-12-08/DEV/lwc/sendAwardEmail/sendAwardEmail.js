import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getEmailDefaults from '@salesforce/apex/SendAwardEmailController.getEmailDefaults';
import getAttachmentInfo from '@salesforce/apex/SendAwardEmailController.getAttachmentInfo';
import sendEmail from '@salesforce/apex/SendAwardEmailController.sendEmail';

const MAX_BYTES = 10 * 1024 * 1024;

export default class SendAwardEmail extends NavigationMixin(LightningElement) {
    _recordId;
    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        if (value && value !== this._recordId) {
            this._recordId = value;
            this.load();
        }
    }

    isLoading = true;
    isSending = false;
    error;
    proposalNumber = '';
    toAddress = '';
    ccAddress = '';
    bccAddress = '';
    subject = '';
    body = '';
    attachments = [];

    async load() {
        this.isLoading = true;
        this.error = undefined;
        try {
            const defaults = await getEmailDefaults({ proposalId: this._recordId });
            this.proposalNumber = defaults.proposalNumber || '';
            this.toAddress = defaults.toAddress || '';
            this.ccAddress = defaults.ccAddress || '';
            this.bccAddress = '';
            this.subject = defaults.subject || '';
            this.body = defaults.body || '';
            this.attachments = [
                ...(defaults.awardLetters || []).map((file) => this.toChip(file, true)),
                ...(defaults.postInterviewDocuments || []).map((file) => this.toChip(file, false, 'Document'))
            ];
        } catch (e) {
            this.error = this.errorMessage(e, 'Could not load the email.');
        } finally {
            this.isLoading = false;
        }
    }

    toChip(file, isAwardLetter, tag) {
        return {
            documentId: file.documentId,
            fileName: file.fileName,
            size: file.size || 0,
            sizeLabel: this.formatSize(file.size || 0),
            tag: tag || (isAwardLetter ? 'Award Letter' : 'Uploaded')
        };
    }

    formatSize(bytes) {
        if (bytes >= 1024 * 1024) {
            return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
        }
        return `${Math.max(1, Math.round(bytes / 1024))} KB`;
    }

    errorMessage(e, fallback) {
        return e?.body?.message || e?.message || fallback;
    }

    get title() {
        return this.proposalNumber ? `Send Email - ${this.proposalNumber}` : 'Send Email';
    }

    get hasAttachments() {
        return this.attachments.length > 0;
    }

    get totalSize() {
        return this.attachments.reduce((sum, file) => sum + file.size, 0);
    }

    get totalSizeLabel() {
        return `${this.attachments.length} file${this.attachments.length === 1 ? '' : 's'} · ${this.formatSize(this.totalSize)} of 10 MB`;
    }

    get isTooLarge() {
        return this.totalSize > MAX_BYTES;
    }

    get sendDisabled() {
        return this.isSending || this.isTooLarge;
    }

    get acceptedFormats() {
        return ['.pdf', '.doc', '.docx', '.xls', '.xlsx', '.png', '.jpg', '.jpeg', '.zip'];
    }

    handleChange(event) {
        this[event.target.dataset.field] = event.detail.value;
        this.error = undefined;
    }

    // files uploaded in the popup are stored on the proposal, then added here as attachments
    async handleUploadFinished(event) {
        const documentIds = event.detail.files.map((file) => file.documentId);
        try {
            const infos = await getAttachmentInfo({ documentIds });
            const known = new Set(this.attachments.map((file) => file.documentId));
            this.attachments = [
                ...this.attachments,
                ...infos.filter((info) => !known.has(info.documentId)).map((info) => this.toChip(info, false))
            ];
        } catch (e) {
            this.error = this.errorMessage(e, 'Could not read the uploaded file.');
        }
    }

    handleRemoveAttachment(event) {
        const id = event.currentTarget.dataset.id;
        this.attachments = this.attachments.filter((file) => file.documentId !== id);
    }

    // View -> Salesforce file preview (this file first, the other attachments can be paged through)
    handleViewAttachment(event) {
        const id = event.currentTarget.dataset.id;
        const ids = [id, ...this.attachments.map((file) => file.documentId).filter((other) => other !== id)];
        this[NavigationMixin.Navigate]({
            type: 'standard__namedPage',
            attributes: { pageName: 'filePreview' },
            state: { recordIds: ids.join(','), selectedRecordId: id }
        });
    }

    handleCancel() {
        this.dispatchEvent(new CustomEvent('cancel'));
    }

    async handleSend() {
        const fields = [...this.template.querySelectorAll('.sae-field')];
        const allValid = fields.reduce((valid, field) => field.reportValidity() && valid, true);
        if (!allValid) {
            return;
        }
        this.isSending = true;
        this.error = undefined;
        try {
            const outcome = await sendEmail({
                proposalId: this._recordId,
                toAddresses: this.toAddress,
                ccAddresses: this.ccAddress,
                bccAddresses: this.bccAddress,
                subject: this.subject,
                body: this.body,
                documentIds: this.attachments.map((file) => file.documentId)
            });
            const message =
                outcome === 'logged'
                    ? 'The email has been sent and logged on the proposal.'
                    : 'The email has been sent, but it could not be logged on the proposal.';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Email sent',
                    message,
                    variant: outcome === 'logged' ? 'success' : 'warning'
                })
            );
            this.dispatchEvent(new CustomEvent('sendcomplete'));
        } catch (e) {
            this.error = this.errorMessage(e, 'The email could not be sent.');
        } finally {
            this.isSending = false;
        }
    }
}