import { api } from 'lwc';
import LightningModal from 'lightning/modal';
import returnPreInterviewDocumentation from '@salesforce/apex/InterviewDocumentsV2Controller.returnPreInterviewDocumentation';

// Length of Proposal__c.Pre_Interview_Doc_Return_Comment__c
const FIELD_LENGTH = 255;
const SEPARATOR_LENGTH = 2; // ', '

// "Return" popup of Pre-Interview Details: earlier comments are read-only, the new one is appended to them.
// Closes with 'saved' after a successful save.
export default class PreInterviewReturnCommentModal extends LightningModal {
    @api proposalId;
    @api previousComment;
    comment = '';
    error;
    isSaving = false;

    get maxLength() {
        const used = this.previousComment ? this.previousComment.length + SEPARATOR_LENGTH : 0;
        return Math.max(FIELD_LENGTH - used, 0);
    }

    // The field is Text(255) and holds every comment, so the room left shrinks with each Return.
    get isFull() {
        return this.maxLength === 0;
    }

    get isSaveDisabled() {
        return this.isSaving || this.isFull;
    }

    get isInputDisabled() {
        return this.isSaving || this.isFull;
    }

    get roomMessage() {
        if (this.isFull) {
            return 'No more comments can be added: the saved comments already use all ' + FIELD_LENGTH + ' characters.';
        }
        return (this.maxLength - this.comment.length) + ' characters left';
    }

    handleChange(event) {
        this.comment = event.target.value;
        this.error = undefined;
    }

    handleCancel() {
        this.close();
    }

    async handleSave() {
        if (this.isSaving) {
            return;
        }
        const returnComment = (this.comment || '').trim();
        if (!returnComment) {
            this.error = 'Please enter return comment.';
            return;
        }
        this.isSaving = true;
        this.disableClose = true;
        try {
            await returnPreInterviewDocumentation({ proposalId: this.proposalId, returnComment });
            this.disableClose = false;
            this.close('saved');
        } catch (error) {
            this.error = error?.body?.message || error?.message || 'Unable to save the return comment.';
            this.disableClose = false;
        } finally {
            this.isSaving = false;
        }
    }
}