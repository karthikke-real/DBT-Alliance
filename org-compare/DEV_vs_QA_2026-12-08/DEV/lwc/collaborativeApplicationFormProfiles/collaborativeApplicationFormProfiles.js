import { LightningElement, api } from 'lwc';
import getInvestigatorProfiles from '@salesforce/apex/CollaborativeApplicationFormController.getInvestigatorProfiles';
import { initials, roleLabel } from 'c/cafUtils';

/*
 * 4. Investigator Profiles / CV - read-only staff view of InvestigatorProfiles.jsx
 * (ResearchTeam in "cvOverview" mode). Invite / remind buttons are not shown.
 */
export default class CollaborativeApplicationFormProfiles extends LightningElement {
    @api heading = '4. Investigator Profiles / CV';
    _recordId;
    members = [];
    isLoading = false;
    error;
    selectedAssociationId;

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

    async load() {
        this.isLoading = true;
        this.error = undefined;
        try {
            this.members = await getInvestigatorProfiles({ proposalId: this._recordId });
        } catch (e) {
            this.members = [];
            this.error = e?.body?.message || e?.message || 'Unable to load the investigator profiles.';
        } finally {
            this.isLoading = false;
        }
    }

    get memberRows() {
        return this.members.map((member) => ({
            associationId: member.associationId,
            initials: initials(member.name),
            displayName: member.name || 'Your profile',
            roleText: roleLabel(member),
            statusText: member.cvStatus,
            statusClass: 'cap-badge ' + this.badgeModifier(member.cvStatus),
            iconName: this.badgeIcon(member.cvStatus)
        }));
    }

    badgeModifier(status) {
        if (status === 'Complete') {
            return 'cap-badge_complete';
        }
        return status === 'In Progress' ? 'cap-badge_progress' : 'cap-badge_none';
    }

    badgeIcon(status) {
        if (status === 'Complete') {
            return 'utility:success';
        }
        return status === 'In Progress' ? 'utility:clock' : 'utility:dash';
    }

    get noMembers() {
        return this.members.length === 0;
    }

    get selectedMember() {
        return this.members.find((member) => member.associationId === this.selectedAssociationId);
    }

    get showCv() {
        return Boolean(this.selectedAssociationId);
    }

    handleView(event) {
        this.selectedAssociationId = event.currentTarget.dataset.id;
    }

    handleCloseCv() {
        this.selectedAssociationId = undefined;
    }

    handleRetry() {
        this.load();
    }
}