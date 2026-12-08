import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getSchemeItems from '@salesforce/apex/BulkCommitteeAssignmentController.getSchemeItems';
import getRounds from '@salesforce/apex/BulkCommitteeAssignmentController.getRounds';
import getProposals from '@salesforce/apex/BulkCommitteeAssignmentController.getProposals';
import getCommitteeMembers from '@salesforce/apex/BulkCommitteeAssignmentController.getCommitteeMembers';
import saveCommitteeAssignments from '@salesforce/apex/BulkCommitteeAssignmentController.saveCommitteeAssignments';

const TYPE_OPTIONS = [
    { label: 'Chair', value: 'Chair' },
    { label: 'Co-chair', value: 'Co-chair' },
    { label: 'Member', value: 'Member' }
];

export default class BulkCommitteeAssignment extends LightningElement {
    isModalOpen = false;
    step = 'proposals';
    schemeItemOptions = [];
    roundOptions = [];
    proposals = [];
    memberStates = [];
    selectedProposalIds = new Set();
    isLoadingProposals = false;
    isLoadingMembers = false;
    isSaving = false;
    selectedSchemeItemId;
    selectedRound;
    openDropdown = null;

    connectedCallback() {
        this._handleWindowClick = () => {
            this.openDropdown = null;
        };
        window.addEventListener('click', this._handleWindowClick);
    }

    disconnectedCallback() {
        window.removeEventListener('click', this._handleWindowClick);
    }

    get isProposalsStep() {
        return this.step === 'proposals';
    }

    get bodyClass() {
        return this.isMembersStep ? 'bca-body bca-body_scroll' : 'bca-body';
    }

    get isMembersStep() {
        return this.step === 'members';
    }

    get selectedSchemeItemLabel() {
        const match = this.schemeItemOptions.find((opt) => opt.value === this.selectedSchemeItemId);
        return match ? match.label : 'Select Scheme Item';
    }

    get selectedRoundLabel() {
        return this.selectedRound ? 'Round ' + this.selectedRound : 'Select Round';
    }

    get schemeDropdownOptions() {
        return this.schemeItemOptions.map((opt) => ({
            ...opt,
            itemClass: opt.value === this.selectedSchemeItemId ? 'bca-dd-item bca-dd-item_selected' : 'bca-dd-item'
        }));
    }

    get roundDropdownOptions() {
        return this.roundOptions.map((opt) => ({
            ...opt,
            itemClass: opt.value === this.selectedRound ? 'bca-dd-item bca-dd-item_selected' : 'bca-dd-item'
        }));
    }

    get isSchemeOpen() {
        return this.openDropdown === 'scheme';
    }

    get isRoundOpen() {
        return this.openDropdown === 'round';
    }

    get schemeTriggerClass() {
        return this.openDropdown === 'scheme' ? 'bca-dd-trigger bca-dd-trigger_open' : 'bca-dd-trigger';
    }

    get roundTriggerClass() {
        return this.openDropdown === 'round' ? 'bca-dd-trigger bca-dd-trigger_open' : 'bca-dd-trigger';
    }

    get roundsDisabled() {
        return !this.selectedSchemeItemId;
    }

    get hasSelection() {
        return !!this.selectedSchemeItemId && !!this.selectedRound;
    }

    get hasProposals() {
        return this.proposals.length > 0;
    }

    get showNoProposals() {
        return this.hasSelection && !this.isLoadingProposals && this.proposals.length === 0;
    }

    get proposalCount() {
        return this.proposals.length;
    }

    get proposalRows() {
        return this.proposals.map((proposal) => ({
            ...proposal,
            isSelected: this.selectedProposalIds.has(proposal.proposalId)
        }));
    }

    get selectedProposalCount() {
        return this.selectedProposalIds.size;
    }

    get allProposalsSelected() {
        return this.proposals.length > 0 && this.selectedProposalIds.size === this.proposals.length;
    }

    get nextDisabled() {
        return this.selectedProposalIds.size === 0;
    }

    get memberRows() {
        return this.memberStates.map((member) => ({
            ...member,
            typeLabel: member.type,
            typeTriggerClass:
                this.openDropdown === 'type-' + member.committeeMemberId
                    ? 'bca-dd-trigger bca-dd-trigger_open'
                    : 'bca-dd-trigger',
            isTypeOpen: this.openDropdown === 'type-' + member.committeeMemberId,
            typeMenuOptions: TYPE_OPTIONS.map((opt) => ({
                ...opt,
                itemClass: opt.value === member.type ? 'bca-dd-item bca-dd-item_selected' : 'bca-dd-item'
            }))
        }));
    }

    get hasMembers() {
        return this.memberStates.length > 0;
    }

    get showNoMembers() {
        return this.isMembersStep && !this.isLoadingMembers && this.memberStates.length === 0;
    }

    get selectedMemberCount() {
        return this.memberStates.filter((member) => member.committeeReviewer).length;
    }

    get saveDisabled() {
        return this.isSaving || this.selectedMemberCount === 0;
    }

    toggleDropdown(event, key) {
        event.stopPropagation();
        this.openDropdown = this.openDropdown === key ? null : key;
    }

    handleSchemeToggle(event) {
        this.toggleDropdown(event, 'scheme');
    }

    handleRoundToggle(event) {
        if (this.roundsDisabled) {
            return;
        }
        this.toggleDropdown(event, 'round');
    }

    handleTypeToggle(event) {
        this.toggleDropdown(event, 'type-' + event.currentTarget.dataset.id);
    }

    handleDropdownClick(event) {
        event.stopPropagation();
    }

    async handleOpen() {
        this.isModalOpen = true;
        if (this.schemeItemOptions.length === 0) {
            try {
                const items = await getSchemeItems();
                this.schemeItemOptions = items.map((item) => ({ label: item.label, value: item.value }));
            } catch (e) {
                this.schemeItemOptions = [];
            }
        }
    }

    handleClose() {
        this.isModalOpen = false;
        this.step = 'proposals';
        this.selectedSchemeItemId = undefined;
        this.selectedRound = undefined;
        this.roundOptions = [];
        this.proposals = [];
        this.memberStates = [];
        this.selectedProposalIds = new Set();
        this.openDropdown = null;
    }

    async handleSchemeItemSelect(event) {
        this.openDropdown = null;
        this.selectedSchemeItemId = event.currentTarget.dataset.value;
        this.selectedRound = undefined;
        this.roundOptions = [];
        this.proposals = [];
        this.selectedProposalIds = new Set();
        try {
            const rounds = await getRounds({ schemeItemId: this.selectedSchemeItemId });
            this.roundOptions = rounds.map((round) => ({ label: round.label, value: round.value }));
        } catch (e) {
            this.roundOptions = [];
        }
    }

    async handleRoundSelect(event) {
        this.openDropdown = null;
        this.selectedRound = event.currentTarget.dataset.value;
        this.selectedProposalIds = new Set();
        await this.loadProposals();
    }

    async loadProposals() {
        if (!this.hasSelection) {
            this.proposals = [];
            return;
        }
        this.isLoadingProposals = true;
        try {
            this.proposals = await getProposals({
                schemeItemId: this.selectedSchemeItemId,
                round: this.selectedRound
            });
        } catch (e) {
            this.proposals = [];
        } finally {
            this.isLoadingProposals = false;
        }
    }

    handleProposalToggle(event) {
        const proposalId = event.currentTarget.dataset.id;
        const next = new Set(this.selectedProposalIds);
        if (next.has(proposalId)) {
            next.delete(proposalId);
        } else {
            next.add(proposalId);
        }
        this.selectedProposalIds = next;
    }

    handleSelectAllProposals(event) {
        if (event.target.checked) {
            this.selectedProposalIds = new Set(this.proposals.map((proposal) => proposal.proposalId));
        } else {
            this.selectedProposalIds = new Set();
        }
    }

    async handleNext() {
        this.step = 'members';
        this.isLoadingMembers = true;
        this.openDropdown = null;
        try {
            const members = await getCommitteeMembers({
                schemeItemId: this.selectedSchemeItemId,
                round: this.selectedRound
            });
            this.memberStates = members.map((member) => ({
                committeeMemberId: member.committeeMemberId,
                memberName: member.memberName,
                organisationName: member.organisationName || '—',
                type: 'Member',
                committeeReviewer: false
            }));
        } catch (e) {
            this.memberStates = [];
            this.showToast('Error', 'Unable to load committee members.', 'error');
        } finally {
            this.isLoadingMembers = false;
        }
    }

    handleBack() {
        this.openDropdown = null;
        this.step = 'proposals';
    }

    updateMember(memberId, changes) {
        this.memberStates = this.memberStates.map((member) =>
            member.committeeMemberId === memberId ? { ...member, ...changes } : member
        );
    }

    handleReviewerChange(event) {
        this.updateMember(event.currentTarget.dataset.id, { committeeReviewer: event.target.checked });
    }

    handleTypeSelect(event) {
        event.stopPropagation();
        const memberId = event.currentTarget.dataset.id;
        this.updateMember(memberId, { type: event.currentTarget.dataset.value });
        this.openDropdown = null;
    }

    async handleSave() {
        const assignments = this.memberStates
            .filter((member) => member.committeeReviewer)
            .map((member) => ({
                committeeMemberId: member.committeeMemberId,
                type: member.type,
                committeeReviewer: true
            }));

        this.isSaving = true;
        try {
            await saveCommitteeAssignments({
                proposalIdsJson: JSON.stringify([...this.selectedProposalIds]),
                assignmentsJson: JSON.stringify(assignments)
            });
            this.showToast('Success', 'Committee assignments saved.', 'success');
            this.handleClose();
        } catch (e) {
            this.showToast('Error', e?.body?.message || e?.message || 'Unable to save committee assignments.', 'error');
        } finally {
            this.isSaving = false;
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}