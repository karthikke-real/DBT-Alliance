import { LightningElement, api } from 'lwc';
import getRMTBApplicationDetails from '@salesforce/apex/RMTBApplicationDetailsController.getRMTBApplicationDetails';

// Step order for the RM Travel Bursaries [RMTB] application form. questionSection is the
// RM_Questionnaire__c.Section__c value whose questions belong on that step (null = no questionnaire).
const SECTIONS = [
    { key: 'eligibility', label: 'Eligibility', questionSection: 'eligibility' },
    { key: 'host', label: 'Host Institute' },
    { key: 'project', label: 'Project Details', questionSection: 'project details' },
    { key: 'cv', label: 'Applicant CV', questionSection: 'applicant cv' },
    { key: 'budget', label: 'Budget' },
    { key: 'sponsor', label: 'Sponsor Details' },
    { key: 'additional', label: 'Additional Info' }
];

// Applicant CV step numbering: 1 Education, 2 Previous posts, then the questionnaire items
// (3 current role, 4 career, 5 Expertise, 6 Total years of experience + supervisor table),
// then 7 Publications.
const CV_QUESTION_START_NUMBER = 3;
const EXPERTISE_PREFIX = 'expertise';
const YEARS_OF_EXPERIENCE_PATTERN = /years of experience/i;

// RM_Questionnaire__c.Question__c is a rich text field: turn paragraph / line breaks into
// newlines, drop the remaining tags and decode entities so the question reads as plain lines.
function questionText(html) {
    return (html || '')
        .replace(/<br\s*\/?>/gi, '\n')
        .replace(/<\/(p|div|li)>/gi, '\n')
        .replace(/<[^>]+>/g, '')
        .replace(/&nbsp;/gi, ' ')
        .replace(/&lt;/gi, '<')
        .replace(/&gt;/gi, '>')
        .replace(/&quot;/gi, '"')
        .replace(/&#0*39;/g, "'")
        .replace(/&amp;/gi, '&')
        .replace(/ /g, ' ')
        .split('\n')
        .map((line) => line.trim())
        .filter(Boolean)
        .join('\n');
}

export default class RmtbApplicationDetails extends LightningElement {
    _recordId;
    details;
    error;
    isLoading = false;
    activeSection = 'eligibility';

    @api
    get recordId() {
        return this._recordId;
    }
    set recordId(value) {
        this._recordId = value;
        if (value) {
            this.load();
        }
    }

    async load() {
        this.isLoading = true;
        this.error = undefined;
        try {
            this.details = await getRMTBApplicationDetails({ proposalId: this._recordId });
        } catch (e) {
            this.details = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load the application.';
        } finally {
            this.isLoading = false;
        }
    }

    // ---- Navigation ----
    get navItems() {
        return SECTIONS.map((section, index) => ({
            key: section.key,
            label: section.label,
            number: index + 1,
            className: 'papf-nav-item' + (this.activeSection === section.key ? ' papf-nav-item_active' : '')
        }));
    }

    handleSelectSection(event) {
        this.activeSection = event.currentTarget.dataset.key;
    }

    get activeSectionLabel() {
        const index = SECTIONS.findIndex((s) => s.key === this.activeSection);
        return `${index + 1}. ${SECTIONS[index].label}`;
    }

    get isEligibility() {
        return this.activeSection === 'eligibility';
    }
    get isProject() {
        return this.activeSection === 'project';
    }
    get isHost() {
        return this.activeSection === 'host';
    }
    get isSponsor() {
        return this.activeSection === 'sponsor';
    }
    get isCv() {
        return this.activeSection === 'cv';
    }
    get isBudget() {
        return this.activeSection === 'budget';
    }
    get isAdditional() {
        return this.activeSection === 'additional';
    }

    // ---- Shared look-and-feel helpers (classes come from the existing application form styles) ----
    radioClass(selected) {
        return 'rmg-radio' + (selected ? ' rmg-radio_selected' : '');
    }

    checkboxClass(checked) {
        return 'papf-checkbox-box' + (checked ? ' papf-checkbox-box_checked' : '');
    }

    get nonProfitBoxClass() {
        return this.checkboxClass(this.host.isNonProfit);
    }

    get biomedicalBoxClass() {
        return this.checkboxClass(this.host.basicBiomedicalResearch);
    }

    // ---- Questionnaire ----
    sectionQuestions(sectionKey) {
        const wanted = SECTIONS.find((s) => s.key === sectionKey).questionSection;
        return (this.details?.questions || [])
            .filter((q) => (q.section || '').trim().toLowerCase() === wanted)
            .sort((a, b) => (a.displayOrder ?? 0) - (b.displayOrder ?? 0));
    }

    mapQuestion(q, sectionKey, index, number) {
        const lines = questionText(q.question).split('\n');
        return {
            key: `${sectionKey}-${index}`,
            number,
            label: lines[0],
            detail: lines.slice(1).filter((l) => l.trim()).join(' '),
            isMandatory: q.isMandatory,
            answer: q.answer,
            yesClass: this.radioClass(q.answer === 'Yes'),
            noClass: this.radioClass(q.answer === 'No')
        };
    }

    get eligibilityQuestions() {
        return this.sectionQuestions('eligibility').map((q, i) => this.mapQuestion(q, 'eligibility', i, i + 1));
    }

    get projectQuestions() {
        return this.sectionQuestions('project').map((q, i) => this.mapQuestion(q, 'project', i, i + 1));
    }

    isExpertise(q) {
        return questionText(q.question).toLowerCase().startsWith(EXPERTISE_PREFIX);
    }

    isYearsOfExperience(q) {
        return YEARS_OF_EXPERIENCE_PATTERN.test(questionText(q.question));
    }

    // Applicant CV questionnaire items except Expertise (checkbox list) and the Total years of
    // experience question (shown after Expertise, followed by the supervisor table).
    get cvQuestions() {
        return this.sectionQuestions('cv')
            .filter((q) => !this.isExpertise(q) && !this.isYearsOfExperience(q))
            .map((q, i) => this.mapQuestion(q, 'cv', i, CV_QUESTION_START_NUMBER + i));
    }

    get expertiseNumber() {
        return CV_QUESTION_START_NUMBER + this.cvQuestions.length;
    }

    get yearsNumber() {
        return this.expertiseNumber + (this.hasExpertise ? 1 : 0);
    }

    get yearsQuestion() {
        const q = this.sectionQuestions('cv').find((item) => this.isYearsOfExperience(item));
        return q ? this.mapQuestion(q, 'cv', 'years', this.yearsNumber) : null;
    }

    get showYearsBlock() {
        return !!this.yearsQuestion || this.hasSupervisedRows;
    }

    get publicationsNumber() {
        return this.yearsNumber + (this.yearsQuestion ? 1 : 0);
    }

    // The Expertise question lists its options as "(A).Name" lines; the saved answer is HTML
    // with the chosen option names separated by <br>.
    get expertiseOptions() {
        const q = this.sectionQuestions('cv').find((item) => this.isExpertise(item));
        if (!q) {
            return [];
        }
        const selected = new Set(
            (q.answer || '')
                .replace(/<br\s*\/?>/gi, '\n')
                .replace(/<\/p>/gi, '\n')
                .replace(/<[^>]+>/g, '')
                .split('\n')
                .map((s) => s.trim().toLowerCase())
                .filter(Boolean)
        );
        return questionText(q.question)
            .split('\n')
            .slice(1)
            .map((line) => line.replace(/^\s*\([A-Za-z]\)\.?\s*/, '').trim())
            .filter(Boolean)
            .map((name, index) => ({
                key: `exp-${index}`,
                name,
                boxClass: this.checkboxClass(selected.has(name.toLowerCase()))
            }));
    }

    get hasExpertise() {
        return this.expertiseOptions.length > 0;
    }

    // ---- Dates / numbers ----
    formatDate(value) {
        if (!value) {
            return '';
        }
        return new Date(value).toLocaleDateString(undefined, {
            year: 'numeric',
            month: 'short',
            day: '2-digit',
            timeZone: 'UTC'
        });
    }

    formatMoney(value) {
        if (value === null || value === undefined) {
            return '—';
        }
        return '₹ ' + Number(value).toLocaleString('en-IN');
    }

    // ---- Host ----
    get host() {
        return this.details?.host || {};
    }
    get hasHost() {
        return !!this.host.name;
    }

    // ---- Applicant CV ----
    // Education rows carrying a Supervisor belong to the supervised-experience table (Start / End /
    // Qualification / Subject / Institution / Supervisor); the rest are the Education cards.
    get hasEducation() {
        return this.educationRows.length > 0;
    }
    get supervisedRows() {
        return (this.details?.education || [])
            .filter((e) => e.supervisor)
            .map((e, index) => ({
                key: `sup-${index}`,
                from: this.formatDate(e.startDate),
                to: this.formatDate(e.endDate),
                qualification: e.qualification,
                subject: e.subject,
                institution: e.institution || e.university,
                supervisor: e.supervisor
            }));
    }
    get hasSupervisedRows() {
        return this.supervisedRows.length > 0;
    }
    get educationRows() {
        return (this.details?.education || [])
            .filter((e) => !e.supervisor)
            .map((e, index) => ({
            key: `edu-${index}`,
            number: String(index + 1),
            from: this.formatDate(e.startDate),
            to: this.formatDate(e.endDate),
            qualification: e.qualification,
            subject: e.subject,
            country: e.country,
            institution: e.institution,
            grade: e.grade,
            higherDegreeBoxClass: this.checkboxClass(e.higherDegree === 'Yes')
        }));
    }
    get hasEmployment() {
        return (this.details?.employment || []).length > 0;
    }
    get employmentRows() {
        return (this.details?.employment || []).map((e, index) => ({
            key: `emp-${index}`,
            from: this.formatDate(e.startDate),
            to: e.isCurrentlyWorking ? 'Present' : this.formatDate(e.endDate),
            position: e.position,
            organisation: e.organisation,
            reportingTo: e.reportingTo,
            currentBoxClass: this.checkboxClass(e.isCurrentlyWorking)
        }));
    }
    get hasPublications() {
        return (this.details?.publications || []).length > 0;
    }
    get publicationRows() {
        return (this.details?.publications || []).map((p, index) => ({
            key: `pub-${index}`,
            number: String(index + 1),
            ...p
        }));
    }

    // ---- Budget ----
    get hasBudget() {
        return (this.details?.budgetItems || []).length > 0;
    }
    get budgetRows() {
        return (this.details?.budgetItems || []).map((b, index) => ({
            key: `bud-${index}`,
            head: b.head,
            cost: this.formatMoney(b.cost)
        }));
    }
    get budgetTotalLabel() {
        return this.formatMoney(this.details?.budgetTotal);
    }

    // ---- Participants / attachments ----
    participantRows(list, prefix) {
        return (list || []).map((p, index) => ({
            ...p,
            key: `${prefix}-${index}`,
            heading: `${p.role || prefix} ${index + 1}`,
            fullName: [p.title, p.firstName, p.lastName].filter(Boolean).join(' '),
            uploadLabel: p.documentUploaded ? 'Submitted' : 'Pending',
            uploadClass: p.documentUploaded ? 'rmg-pill rmg-pill_yes' : 'rmg-pill rmg-pill_pending'
        }));
    }
    get sponsorRows() {
        return this.participantRows(this.details?.sponsors, 'Sponsor');
    }
    get hasSponsors() {
        return this.sponsorRows.length > 0;
    }
    get additionalRows() {
        return this.participantRows(this.details?.additionalParticipants, 'Participant');
    }
    get hasAdditional() {
        return this.additionalRows.length > 0;
    }
    get attachmentRows() {
        return (this.details?.attachments || []).map((a, index) => ({
            ...a,
            key: `att-${index}`,
            hasLink: !!a.link
        }));
    }
    get hasAttachments() {
        return this.attachmentRows.length > 0;
    }
}