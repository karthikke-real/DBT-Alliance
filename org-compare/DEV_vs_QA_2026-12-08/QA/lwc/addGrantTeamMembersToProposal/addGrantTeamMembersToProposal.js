import { LightningElement, api, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { CloseActionScreenEvent } from 'lightning/actions';
import { RefreshEvent } from 'lightning/refresh';
import { getRecordNotifyChange } from 'lightning/uiRecordApi';
import { refreshApex } from '@salesforce/apex';
import getSchemeMembers from '@salesforce/apex/AddGrantTeamMembersToProposal.getSchemeMembers';
import addGrantTeamMembersToProposal from '@salesforce/apex/AddGrantTeamMembersToProposal.addGrantTeamMembersToProposal';

export default class AddGrantTeamMembersToProposal extends LightningElement {
    @api recordId;

    users = [];
    searchKey = '';
    error;
    isLoading = true;
    isSaving = false;
    wiredSchemeMembersResult;

    @wire(getSchemeMembers, { proposalId: '$recordId' })
    wiredSchemeMembers(result) {
        this.wiredSchemeMembersResult = result;
        const { data, error } = result;
        this.isLoading = false;

        if (data) {
            this.users = data.map((member) => ({
                ...member,
                selected: false,
                activeLabel: member.isActive ? 'Yes' : 'No',
                rowClass: member.isAlreadyAdded
                    ? 'slds-hint-parent member-row-disabled'
                    : 'slds-hint-parent'
            }));
            this.error = undefined;
        } else if (error) {
            this.users = [];
            this.error = error;
        }
    }

    get hasUsers() {
        return this.users.length > 0;
    }

    get filteredUsers() {
        const key = this.searchKey.trim().toLowerCase();
        if (!key) {
            return this.users;
        }

        return this.users.filter((user) =>
            [user.name, user.email, user.username, user.role]
                .join(' ')
                .toLowerCase()
                .includes(key)
        );
    }

    get hasFilteredUsers() {
        return this.filteredUsers.length > 0;
    }

    get selectedUserIds() {
        return this.users
            .filter((user) => user.selected && !user.isAlreadyAdded)
            .map((user) => user.id);
    }

    get isAddDisabled() {
        return this.isSaving || this.selectedUserIds.length === 0;
    }

    get selectionSummary() {
        const selectedCount = this.selectedUserIds.length;
        const availableCount = this.users.filter((user) => !user.isAlreadyAdded).length;

        if (selectedCount === 0) {
            return `${availableCount} member(s) available`;
        }
        return `${selectedCount} of ${availableCount} selected`;
    }

    handleSearchChange(event) {
        this.searchKey = event.target.value || '';
    }

    handleUserSelect(event) {
        const memberId = event.target.dataset.id;
        const isSelected = event.target.checked;
        const user = this.users.find((item) => item.id === memberId);

        if (!user || user.isAlreadyAdded) {
            return;
        }

        this.users = this.users.map((item) =>
            item.id === memberId ? { ...item, selected: isSelected } : item
        );
    }

    async handleAddMembers() {
        if (!this.recordId) {
            this.showToast('Error', 'Proposal record Id is missing.', 'error');
            return;
        }
        if (this.selectedUserIds.length === 0) {
            this.showToast('Error', 'Select at least one Grant Team Member.', 'error');
            return;
        }

        this.isSaving = true;

        try {
            const addedCount = await addGrantTeamMembersToProposal({
                proposalId: this.recordId,
                userIds: this.selectedUserIds
            });

            getRecordNotifyChange([{ recordId: this.recordId }]);
            this.dispatchEvent(new RefreshEvent());

            this.showToast(
                'Success',
                `${addedCount} Grant Team Member(s) added to this Proposal successfully.`,
                'success'
            );
            this.isSaving = false;
            this.dispatchEvent(new CloseActionScreenEvent());

            // Invalidate cached member list for the next time this action is opened.
            refreshApex(this.wiredSchemeMembersResult);
        } catch (error) {
            this.showToast('Error', this.getErrorMessage(error), 'error');
            this.isSaving = false;
        }
    }

    handleCancel() {
        this.dispatchEvent(new CloseActionScreenEvent());
    }

    showToast(title, message, variant) {
        this.dispatchEvent(
            new ShowToastEvent({
                title,
                message,
                variant
            })
        );
    }

    getErrorMessage(error) {
        if (error?.body?.message) {
            return error.body.message;
        }
        if (Array.isArray(error?.body) && error.body.length > 0) {
            return error.body.map((item) => item.message).join(', ');
        }
        return error?.message || 'Unable to add Grant Team Members.';
    }
}