import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getPreAwardDetails from '@salesforce/apex/PreAwardDeclarationController.getPreAwardDetails';
import markDocsVerified from '@salesforce/apex/PreAwardDeclarationController.markDocsVerified';
import markDocsReturned from '@salesforce/apex/PreAwardDeclarationController.markDocsReturned';
import getReturnComment from '@salesforce/apex/PreAwardDeclarationController.getReturnComment';

/*
 * Read-only view of the Pre-Award Formalities & Declaration stage (Post-Interview tab, "Pre-Award
 * Declaration" button) - mirrors the sections and conditions of the React applicant portal's
 * Pre-Award Formalities page (reactproject/src/pages/preAward/PreAwardFormalities.jsx), but shows
 * only what the applicant already submitted. No editing, no file upload - everything here is
 * already on the Proposal/Applicant_Proposal_Association/Additional_Partcipant/Other_Grants/
 * Human/Animals records.
 *
 * Section applicability mirrors the React page's own regex gates on the scheme name:
 *   - PhD Viva: ECF / CPHE / early career / public health early
 *   - Mentor Letter: IF / CPHI / intermediate
 *   - Revised Budget: only when Expense_Detail__c rows exist
 *   - Ethics: only when a Human__c/Animals__c record exists AND the Proposal's own ethics
 *     questions weren't answered "no"/"yes" (respectively) to rule it out
 * Sections are numbered sequentially over just the applicable ones, same as the React page.
 */
const PHD_VIVA_SCHEME_PATTERN = /\[ECF\]|\[CPHE\]|early career|public health early/i;
const MENTOR_LETTER_SCHEME_PATTERN = /\[IF\]|\[CPHI\]|intermediate/i;

// Exact picklist text, mirrors reactproject/src/services/preAwardService.js's option constants -
// used only to highlight which pill the applicant picked, same as the React ChoiceRow component.
const START_DATE_OPTIONS = ['Yes, I agree', 'No, I would like to request a different Start Date'];
const PHD_STATUS_OPTIONS = ['PhD viva successfully completed', 'PhD viva scheduled but not completed', 'Awaiting viva date', 'Other'];
const PERSONAL_SUPPORT_OPTIONS = ['No change', 'Yes,salary/support arrangement has changed'];
const BUDGET_DECISION_OPTIONS = [
    { value: 'Accept Revised Budget', label: 'Accept Revised Budget' },
    { value: 'Request Discussion', label: 'Request Discussion / Clarification' }
];

function formatDate(value) {
    if (!value) {
        return '—';
    }
    const date = new Date(`${value}T00:00:00Z`);
    if (Number.isNaN(date.getTime())) {
        return value;
    }
    return date.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric', timeZone: 'UTC' });
}

function formatDateTime(value) {
    if (!value) {
        return '—';
    }
    const date = new Date(value);
    if (Number.isNaN(date.getTime())) {
        return value;
    }
    return date.toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric' });
}

function formatAmount(value) {
    if (value === null || value === undefined || value === '') {
        return '—';
    }
    return new Intl.NumberFormat('en-IN', { maximumFractionDigits: 0 }).format(value);
}

function orDash(value) {
    return value === null || value === undefined || value === '' ? '—' : value;
}

/*
 * Other_Grants__c.Status__c is the upload status of the row's supporting document, not the
 * funding's own status - showing it as "status at application" would be wrong, so it's used only
 * when it ISN'T one of these doc-upload values; otherwise Decision_on_previous_application__c is
 * what the application actually recorded. Mirrors fundingRows.js's DOCUMENT_STATUSES/statusAtApplicationOf.
 */
const DOCUMENT_STATUSES = new Set(['Pending', 'Submitted/uploaded', 'Re-Submit', 'Approved']);
function statusAtApplicationOf(row) {
    const status = row.statusAtApplication || '';
    if (status && !DOCUMENT_STATUSES.has(status)) {
        return status;
    }
    return row.decisionOnPreviousApplication || '';
}

export default class PreAwardDeclarationView extends LightningElement {
    _recordId;
    data;
    isLoading = true;
    error;
    isVerifying = false;
    showVerifyConfirm = false;
    // Set by the parent to offer the "Return" button.
    @api allowReturn = false;
    isReturning = false;
    showReturnConfirm = false;
    previousReturnComment = '';
    newReturnComment = '';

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
            this.data = await getPreAwardDetails({ proposalId });
        } catch (error) {
            this.data = undefined;
            this.error = (error && error.body && error.body.message) || (error && error.message) || 'Unable to load Pre-Award details.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !this.isLoading && !this.error && this.data;
    }

    // ---- Proposal overview strip (top of page) ----
    get applicationIdLabel() {
        return orDash(this.data && this.data.applicationId);
    }
    get projectTitleLabel() {
        return orDash(this.data && this.data.projectTitle);
    }
    get schemeNameLabel() {
        return orDash(this.data && this.data.schemeName);
    }
    get proposalStatusLabel() {
        return orDash(this.data && this.data.proposalStatus);
    }
    get overviewProposedStartDateLabel() {
        return formatDate(this.data && this.data.proposedStartDate);
    }
    get schemeStartDateLabel() {
        return formatDateTime(this.data && this.data.schemeStartDate);
    }
    get schemeEndDateLabel() {
        return formatDateTime(this.data && this.data.schemeEndDate);
    }

    get isFellowship() {
        const scheme = this.data && this.data.schemeName;
        return !scheme || /fellow/i.test(scheme);
    }

    get isCollaborativeGrant() {
        return !this.isFellowship;
    }

    get showPhdViva() {
        const scheme = this.data && this.data.schemeName;
        return Boolean(scheme) && PHD_VIVA_SCHEME_PATTERN.test(scheme);
    }

    get showMentorLetter() {
        const scheme = this.data && this.data.schemeName;
        return Boolean(scheme) && MENTOR_LETTER_SCHEME_PATTERN.test(scheme);
    }

    get showBudget() {
        return Boolean(this.data && this.data.revisedBudget && this.data.revisedBudget.expenseDetails
            && this.data.revisedBudget.expenseDetails.length > 0);
    }

    get showHumanEthics() {
        if (!this.data || !this.data.humanEthics) {
            return false;
        }
        const answer = (this.data.includesHumanParticipantsStemCells || '').toLowerCase();
        return answer !== 'no';
    }

    get showAnimalEthics() {
        if (!this.data || !this.data.animalEthics) {
            return false;
        }
        const answer = (this.data.noWorkOnAnimalsOrAnimalTissue || '').toLowerCase();
        return answer !== 'yes';
    }

    get showEthicsSection() {
        return this.showHumanEthics || this.showAnimalEthics;
    }

    get mentor() {
        return this.data && this.data.mentors && this.data.mentors.length > 0 ? this.data.mentors[0] : null;
    }

    get hasMentor() {
        return Boolean(this.mentor);
    }

    get otherFellowshipsGrants() {
        return (this.data && this.data.otherFellowshipsGrants) || [];
    }

    get hasOtherFellowshipsGrants() {
        return this.otherFellowshipsGrants.length > 0;
    }

    // Section 5's section-level Yes/No answer ("Have there been any changes...?") and its
    // Declaration/Confirm checkbox aren't their own record - mirrors React's fundingDeclaration():
    // they live on whichever Other_Grants__c row happens to have
    // Changes_In_Grants_Funding_Applications__c populated (set once, when the applicant first
    // answers the section), not a dedicated "declaration" record.
    get fundingDeclarationRow() {
        return this.otherFellowshipsGrants.find((row) => row.changesInGrantsFundingApplications) || null;
    }
    get hasFundingDeclaration() {
        return Boolean(this.fundingDeclarationRow);
    }
    get otherFundingChangeOptions() {
        const current = this.fundingDeclarationRow ? this.fundingDeclarationRow.changesInGrantsFundingApplications : null;
        return ['No', 'Yes'].map((value) => ({
            key: value,
            label: value,
            className: value === current ? 'pad-choice-card pad-choice-card_selected' : 'pad-choice-card',
            dotClassName: value === current ? 'pad-choice-dot pad-choice-dot_selected' : 'pad-choice-dot'
        }));
    }
    get fundingDeclarationIsNoChange() {
        return Boolean(this.fundingDeclarationRow) && this.fundingDeclarationRow.changesInGrantsFundingApplications === 'No';
    }
    get fundingDeclarationIsChanged() {
        return Boolean(this.fundingDeclarationRow) && this.fundingDeclarationRow.changesInGrantsFundingApplications === 'Yes';
    }
    get fundingDeclarationCheckboxClass() {
        return this.fundingDeclarationRow && this.fundingDeclarationRow.confirmNoChangesSinceMyIAAppl === true
            ? 'pad-checkbox pad-checkbox_checked'
            : 'pad-checkbox';
    }

    // "I confirm" under a "Yes" answer: the applicant's own APA field, not the Other_Grants__c one used for "No".
    get currentStatusCheckboxClass() {
        return this.data && this.data.confirmCurrentStatus === true ? 'pad-checkbox pad-checkbox_checked' : 'pad-checkbox';
    }

    // Sequentially numbered, applicable-only sections - mirrors the React page's own renumbering.
    get sections() {
        const defs = [
            { key: 'startDate', title: 'Pre-Award Entry Details & Proposed Start Date', shortTitle: 'Proposed Start Date', applies: true, done: this.data && this.data.proposedStartDateConfirmed === true },
            { key: 'phdViva', title: 'PhD Viva Completion', shortTitle: 'PhD Viva Completion', appliesTo: 'ECF & CPHE Only', applies: this.showPhdViva, done: this.data && this.data.phdVivaCompletionConfirmed === true },
            { key: 'timeCommitment', title: 'Time Commitment', shortTitle: 'Time Commitment', applies: true, done: this.data && this.data.timeCommitmentConfirmed === true },
            { key: 'mentorLetter', title: 'Revised Mentor Letter', shortTitle: 'Revised Mentor Letter', appliesTo: 'Intermediate & CPHI Only', applies: this.showMentorLetter, done: Boolean(this.mentor && this.mentor.mentorAgreedContinueSupportFellow) },
            { key: 'otherFunding', title: 'Other Fellowships & Grants – Current Status', shortTitle: 'Other Fellowships & Grants', applies: true, done: this.hasOtherFellowshipsGrants },
            { key: 'personalSupport', title: 'Personal Support', shortTitle: 'Personal Support Status', applies: true, done: Boolean(this.data && this.data.personalSupportCost && this.data.personalSupportCost.anyChangeInPersonalSalary) },
            { key: 'budget', title: 'Revised Budget', shortTitle: 'Budget Revision', applies: this.showBudget, done: Boolean(this.data && this.data.revisedBudget && this.data.revisedBudget.revisedBudgetAccepted === true) },
            { key: 'ethics', title: 'Ethics Approvals', shortTitle: 'Ethics Approvals', applies: this.showEthicsSection, done: this.ethicsDone },
            { key: 'declaration', title: 'Final Declaration & Submission', shortTitle: 'Final Declaration', applies: true, done: this.data && this.data.completeAndAccurate === true }
        ];
        let index = 0;
        return defs.filter((def) => def.applies).map((def) => {
            index += 1;
            return {
                ...def,
                index,
                statusLabel: def.done ? 'Completed' : 'Pending',
                statusClass: def.done ? 'pad-chip pad-chip_done' : 'pad-chip pad-chip_pending',
                statusIcon: def.done ? 'utility:check' : 'utility:warning'
            };
        });
    }

    indexOf(key) {
        const section = this.sections.find((candidate) => candidate.key === key);
        return section ? section.index : null;
    }
    get startDateIndex() { return this.indexOf('startDate'); }
    get phdVivaIndex() { return this.indexOf('phdViva'); }
    get timeCommitmentIndex() { return this.indexOf('timeCommitment'); }
    get mentorLetterIndex() { return this.indexOf('mentorLetter'); }
    get otherFundingIndex() { return this.indexOf('otherFunding'); }
    get personalSupportIndex() { return this.indexOf('personalSupport'); }
    get budgetIndex() { return this.indexOf('budget'); }
    get ethicsIndex() { return this.indexOf('ethics'); }
    get declarationIndex() { return this.indexOf('declaration'); }

    get startDateDone() { return this.doneOf('startDate'); }
    get phdVivaDone() { return this.doneOf('phdViva'); }
    get timeCommitmentDone() { return this.doneOf('timeCommitment'); }
    get mentorLetterSectionDone() { return this.doneOf('mentorLetter'); }
    get otherFundingDone() { return this.doneOf('otherFunding'); }
    get personalSupportDone() { return this.doneOf('personalSupport'); }
    get budgetDone() { return this.doneOf('budget'); }
    get ethicsSectionDone() { return this.doneOf('ethics'); }
    get declarationDone() { return this.doneOf('declaration'); }

    doneOf(key) {
        const section = this.sections.find((candidate) => candidate.key === key);
        return section ? section.statusClass : 'pad-chip pad-chip_pending';
    }
    statusLabelOf(key) {
        const section = this.sections.find((candidate) => candidate.key === key);
        return section ? section.statusLabel : 'Pending';
    }
    statusIconOf(key) {
        const section = this.sections.find((candidate) => candidate.key === key);
        return section ? section.statusIcon : 'utility:warning';
    }
    get startDateStatusIcon() { return this.statusIconOf('startDate'); }
    get phdVivaStatusIcon() { return this.statusIconOf('phdViva'); }
    get timeCommitmentStatusIcon() { return this.statusIconOf('timeCommitment'); }
    get mentorLetterStatusIcon() { return this.statusIconOf('mentorLetter'); }
    get otherFundingStatusIcon() { return this.statusIconOf('otherFunding'); }
    get personalSupportStatusIcon() { return this.statusIconOf('personalSupport'); }
    get budgetStatusIcon() { return this.statusIconOf('budget'); }
    get ethicsStatusIcon() { return this.statusIconOf('ethics'); }
    get declarationStatusIcon() { return this.statusIconOf('declaration'); }
    get startDateStatusLabel() { return this.statusLabelOf('startDate'); }
    get phdVivaStatusLabel() { return this.statusLabelOf('phdViva'); }
    get timeCommitmentStatusLabel() { return this.statusLabelOf('timeCommitment'); }
    get mentorLetterStatusLabel() { return this.statusLabelOf('mentorLetter'); }
    get otherFundingStatusLabel() { return this.statusLabelOf('otherFunding'); }
    get personalSupportStatusLabel() { return this.statusLabelOf('personalSupport'); }
    get budgetStatusLabel() { return this.statusLabelOf('budget'); }
    get ethicsStatusLabel() { return this.statusLabelOf('ethics'); }
    get declarationStatusLabel() { return this.statusLabelOf('declaration'); }

    get ethicsDone() {
        const humanOk = !this.showHumanEthics || Boolean(this.data.humanEthics.status);
        const animalOk = !this.showAnimalEthics || Boolean(this.data.animalEthics.status);
        return humanOk && animalOk;
    }

    // ---- Section 1: Start Date ----
    get proposedStartDateLabel() {
        return formatDate(this.data && this.data.proposedStartDate);
    }
    get agreeWithStartDateLabel() {
        return orDash(this.data && this.data.doYouAgreeWithProposedStartDate);
    }
    get requestedStartDateLabel() {
        return formatDate(this.data && this.data.requestedStartDate);
    }
    get startDateReasonLabel() {
        return orDash(this.data && this.data.reasonForProposedDateChangeRemarks);
    }
    get hasRequestedStartDate() {
        return Boolean(this.data && this.data.requestedStartDate);
    }

    // ---- Section 2: PhD Viva ----
    get currentPhdStatusLabel() {
        return orDash(this.data && this.data.currentPhdStatus);
    }
    get vivaCompletionDateLabel() {
        return formatDate(this.data && this.data.vivaCompletionDate);
    }
    get expectedCompletionVivaDateLabel() {
        return formatDate(this.data && this.data.expectedCompletionVivaDate);
    }
    get universityInstitutionLabel() {
        return orDash(this.data && this.data.universityInstitution);
    }
    get phdRemarksLabel() {
        return orDash(this.data && this.data.remarks);
    }

    // ---- Section 3: Time Commitment ----
    get timeCommitmentAgreedLabel() {
        return this.data && this.data.agreeToComplyWithTimeCommitment === true ? 'Yes' : 'No';
    }
    get timeCommitmentDateLabel() {
        return formatDate(this.data && this.data.timeCommitmentDeclarationDate);
    }
    get timeCommitmentCheckboxClass() {
        return this.data && this.data.agreeToComplyWithTimeCommitment === true ? 'pad-checkbox pad-checkbox_checked' : 'pad-checkbox';
    }

    // ---- Section 4: Mentor Letter ----
    get mentorAgreedLabel() {
        return orDash(this.mentor && this.mentor.mentorAgreedContinueSupportFellow);
    }
    get mentorLetterDateLabel() {
        return formatDate(this.mentor && this.mentor.letterDate);
    }
    get mentorLetterDocumentLink() {
        return this.mentor && this.mentor.letterDocumentLink;
    }
    get hasMentorLetterDocument() {
        return Boolean(this.mentorLetterDocumentLink);
    }

    // ---- Section 5: Other Fellowships & Grants ----
    // Mirrors fundingRows.js's fundingRowsFrom(): merges the 'Other Grants' (newly applied-for,
    // added by the applicant) and 'Previous DBT Grants' (declared back on the application, Step
    // 5's current-status update) buckets into one list, with the same name/funder fallback chain.
    get fundingRows() {
        return this.otherFellowshipsGrants.map((row) => {
            const name = row.fundingFellowshipName || row.previousApplicationProjectTitle || row.previousScheme || 'Untitled';
            const funder = row.funder || row.previousScheme || '—';
            const atApplication = statusAtApplicationOf(row);
            const subParts = [`Funder: ${funder}`];
            if (row.previousApplicationReferenceNumber) {
                subParts.push(`Ref: ${row.previousApplicationReferenceNumber}`);
            }
            if (atApplication) {
                subParts.push(`At application: ${atApplication}`);
            }
            return {
                key: row.id,
                name,
                typeOfFunding: row.typeOfFunding,
                hasType: Boolean(row.typeOfFunding),
                statusLabel: row.currentStatus || 'Status not updated',
                statusClass: row.currentStatus ? 'pad-pill pad-pill_status' : 'pad-pill pad-pill_status pad-pill_status_muted',
                subLabel: subParts.join(' | '),
                remarksLabel: orDash(row.remarks),
                hasRemarks: Boolean(row.remarks),
                grantsTypeLabel: row.grantsType || '—'
            };
        });
    }

    // ---- Section 6: Personal Support ----
    get personalSupportCost() {
        return (this.data && this.data.personalSupportCost) || {};
    }
    get personalSupportChangedLabel() {
        return orDash(this.personalSupportCost.anyChangeInPersonalSalary);
    }
    get personalSupportChanged() {
        return Boolean(this.personalSupportCost.anyChangeInPersonalSalary)
            && this.personalSupportCost.anyChangeInPersonalSalary !== 'No change';
    }
    get personalSupportEmployerLabel() {
        return orDash(this.personalSupportCost.currentEmployerInstitution);
    }
    get personalSupportCurrentLabel() {
        return orDash(this.personalSupportCost.currentSalarySupport);
    }
    get personalSupportSourceLabel() {
        return orDash(this.personalSupportCost.supportSource);
    }
    get personalSupportAmountLabel() {
        return orDash(this.personalSupportCost.amountPercentageSupported);
    }
    get personalSupportEffectiveDateLabel() {
        return formatDate(this.personalSupportCost.effectiveDate);
    }
    get personalSupportExplanationLabel() {
        return orDash(this.personalSupportCost.explanation);
    }
    get personalSupportDocumentLink() {
        return this.personalSupportCost.supportDocumentLink;
    }
    get hasPersonalSupportDocument() {
        return Boolean(this.personalSupportDocumentLink);
    }

    // ---- Section 7: Revised Budget ----
    get revisedBudget() {
        return (this.data && this.data.revisedBudget) || {};
    }
    get budgetRows() {
        return (this.revisedBudget.expenseDetails || []).map((row) => ({
            key: row.id,
            budgetHead: orDash(row.budgetHead),
            requestedLabel: formatAmount(row.requestedAmount),
            revisedLabel: formatAmount(row.approvedAmount),
            differenceLabel: formatAmount(row.difference),
            differenceClass: row.difference < 0 ? 'pad-amount pad-amount_cut' : 'pad-amount',
            reason: orDash(row.reason)
        }));
    }
    get totalRequestedLabel() {
        return formatAmount(this.revisedBudget.totalRequestAmount);
    }
    get totalApprovedLabel() {
        return formatAmount(this.revisedBudget.totalApprovedAmount);
    }
    get budgetDecisionLabel() {
        return orDash(this.revisedBudget.totalTransferBudgetDecision);
    }
    get budgetClarificationLabel() {
        return orDash(this.revisedBudget.clarificationForRequestDiscussion);
    }
    get hasBudgetClarification() {
        return this.revisedBudget.totalTransferBudgetDecision === 'Request Discussion';
    }

    // ---- Section 8: Ethics ----
    get humanEthicsLabels() {
        const record = this.data && this.data.humanEthics;
        if (!record) {
            return null;
        }
        return {
            statusLabel: orDash(record.status),
            committeeNameLabel: orDash(record.committeeName),
            approvalReferenceLabel: orDash(record.approvalReference),
            approvalDateLabel: formatDate(record.approvalDate),
            validUntilLabel: formatDate(record.validUntil),
            certificateLink: record.certificateLink,
            hasCertificate: Boolean(record.certificateLink)
        };
    }
    get animalEthicsLabels() {
        const record = this.data && this.data.animalEthics;
        if (!record) {
            return null;
        }
        return {
            statusLabel: orDash(record.status),
            committeeNameLabel: orDash(record.committeeName),
            approvalReferenceLabel: orDash(record.approvalReference),
            approvalDateLabel: formatDate(record.approvalDate),
            validUntilLabel: formatDate(record.validUntil),
            certificateLink: record.certificateLink,
            hasCertificate: Boolean(record.certificateLink)
        };
    }

    // ---- Section 9: Declaration ----
    get declarationAgreedLabel() {
        return this.data && this.data.completeAndAccurate === true ? 'Yes' : 'No';
    }
    get declarationDateLabel() {
        return formatDate(this.data && this.data.preAwardFormalityDeclarationCaptured);
    }
    get declarationCheckboxClass() {
        return this.data && this.data.completeAndAccurate === true ? 'pad-checkbox pad-checkbox_checked' : 'pad-checkbox';
    }

    // ---- Choice-pill rows (read-only "which option was picked" rendering) ----
    choiceOptions(options, current) {
        return options.map((option) => ({
            key: option,
            label: option,
            className: option === current ? 'pad-choice-card pad-choice-card_selected' : 'pad-choice-card',
            dotClassName: option === current ? 'pad-choice-dot pad-choice-dot_selected' : 'pad-choice-dot'
        }));
    }
    get startDateOptions() {
        return this.choiceOptions(START_DATE_OPTIONS, this.data && this.data.doYouAgreeWithProposedStartDate);
    }
    get phdStatusOptions() {
        return this.choiceOptions(PHD_STATUS_OPTIONS, this.data && this.data.currentPhdStatus);
    }
    get personalSupportOptions() {
        return this.choiceOptions(PERSONAL_SUPPORT_OPTIONS, this.personalSupportCost.anyChangeInPersonalSalary);
    }
    get budgetDecisionOptions() {
        const current = this.revisedBudget.totalTransferBudgetDecision;
        return BUDGET_DECISION_OPTIONS.map((option) => ({
            key: option.value,
            label: option.label,
            className: option.value === current ? 'pad-choice-card pad-choice-card_selected' : 'pad-choice-card',
            dotClassName: option.value === current ? 'pad-choice-dot pad-choice-dot_selected' : 'pad-choice-dot'
        }));
    }

    // ---- Final declaration summary table ----
    get declarationSummaryRows() {
        return this.sections
            .filter((section) => section.key !== 'declaration')
            .map((section) => ({
                key: section.key,
                title: section.shortTitle,
                statusClass: section.statusClass,
                statusLabel: section.statusLabel,
                statusIcon: section.statusIcon
            }));
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }

    // ---- Pre-Award Docs Verification (Grants Team "Verified" button) ----
    get preAwardDocsVerificationStatus() {
        return this.data && this.data.preAwardDocsVerificationStatus;
    }
    get isPreAwardDocsVerified() {
        return this.preAwardDocsVerificationStatus === 'Verified';
    }
    // "Verify" while the proposal's Pre_Award_Docs_Verification_Status__c is not Verified; "Verified" once it is
    get verifyButtonLabel() {
        return this.isPreAwardDocsVerified ? 'Verified' : 'Verify';
    }
    get isVerifyButtonDisabled() {
        return this.isVerifying || this.isReturning || this.isPreAwardDocsVerified;
    }

    get isPreAwardDocsReturned() {
        return this.preAwardDocsVerificationStatus === 'Return';
    }

    // Disabled while saving, and once the documents have been returned or verified.
    get isReturnButtonDisabled() {
        return this.isVerifying || this.isReturning || !this.data || this.isPreAwardDocsReturned || this.isPreAwardDocsVerified;
    }

    get showReturnedMessage() {
        return this.allowReturn && this.isPreAwardDocsReturned;
    }

    async handleReturn() {
        this.newReturnComment = '';
        try {
            this.previousReturnComment = (await getReturnComment({ proposalId: this._recordId })) || '';
        } catch (e) {
            this.previousReturnComment = '';
        }
        this.showReturnConfirm = true;
    }

    get hasPreviousReturnComment() {
        return !!this.previousReturnComment;
    }

    // the saved field is 255 characters: previous comment + ', ' + new comment must fit
    get returnCommentMaxLength() {
        const used = this.previousReturnComment ? this.previousReturnComment.length + 2 : 0;
        return Math.max(0, 255 - used);
    }

    get isConfirmReturnDisabled() {
        return this.isReturning || !this.newReturnComment || !this.newReturnComment.trim();
    }

    handleReturnCommentChange(event) {
        this.newReturnComment = event.target.value;
    }

    handleCancelReturnConfirm() {
        this.showReturnConfirm = false;
    }

    async handleConfirmReturn() {
        this.showReturnConfirm = false;
        if (!this._recordId) {
            return;
        }
        this.isReturning = true;
        try {
            await markDocsReturned({ proposalId: this._recordId, comment: this.newReturnComment });
            this.data = { ...this.data, preAwardDocsVerificationStatus: 'Return' };
            this.dispatchEvent(new ShowToastEvent({ title: 'Returned', message: 'Pre-Award documents returned to the applicant.', variant: 'success' }));
            this.dispatchEvent(new CustomEvent('returned', { detail: { proposalId: this._recordId } }));
        } catch (error) {
            const message = (error && error.body && error.body.message) || (error && error.message) || 'Unable to return the documents.';
            this.dispatchEvent(new ShowToastEvent({ title: 'Error', message, variant: 'error' }));
        } finally {
            this.isReturning = false;
        }
    }

    handleVerify() {
        this.showVerifyConfirm = true;
    }

    handleCancelVerifyConfirm() {
        this.showVerifyConfirm = false;
    }

    async handleConfirmVerify() {
        this.showVerifyConfirm = false;
        if (!this._recordId) {
            return;
        }
        this.isVerifying = true;
        try {
            await markDocsVerified({ proposalId: this._recordId });
            this.data = { ...this.data, preAwardDocsVerificationStatus: 'Verified' };
            this.dispatchEvent(new ShowToastEvent({ title: 'Success', message: 'Pre-Award documents marked as Verified.', variant: 'success' }));
            this.dispatchEvent(new CustomEvent('verified', { detail: { proposalId: this._recordId } }));
        } catch (error) {
            const message = (error && error.body && error.body.message) || (error && error.message) || 'Unable to update verification status.';
            this.dispatchEvent(new ShowToastEvent({ title: 'Error', message, variant: 'error' }));
        } finally {
            this.isVerifying = false;
        }
    }
}