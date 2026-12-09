import { LightningElement, api } from 'lwc';
import getRMFApplicationDetails from '@salesforce/apex/RMFApplicationDetailsController.getRMFApplicationDetails';

// Step order for the RM Fellowships [RMF] application form. questionSection is the
// RM_Questionnaire__c.Section__c value whose questions belong on that step (null = no questionnaire).
const SECTIONS = [
    { key: 'nominee', label: 'Nominee Details' },
    { key: 'host', label: 'Host Institution Details', questionSection: 'host institution details' },
    { key: 'project', label: 'Project Details', questionSection: 'project details' },
    { key: 'cv', label: 'Applicant CV', questionSection: 'applicant cv' },
    { key: 'budget', label: 'Budget' },
    { key: 'sponsor', label: 'Sponsor Details' },
    { key: 'additional', label: 'Additional Information' }
];

const BUDGET_TABS = [
    { key: 'salary', label: 'A. Salary' },
    { key: 'training', label: 'B. Training' },
    { key: 'misc', label: 'C. Miscellaneous' },
    { key: 'overall', label: 'D. Overall Budget' }
];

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

const MAX_BUDGET = 2800000;
const LAKH = 100000;

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const MILESTONE_COLORS = ['#5b6ee1', '#16a085', '#e67e22', '#c0392b', '#8e44ad', '#2c3e50'];
const MIN_GANTT_YEARS = 5;
const MILESTONE_QUESTION = /major milestones/i;

// Applicant CV questionnaire items before / after the Publications block: the first two (statement of
// interest, career choice) are Q3 / Q4; the third (time commitment) is Q6, after Publications (Q5).
const CV_ITEMS_BEFORE_PUBLICATIONS = 2;
// Total years of experience question: Q5 with the supervisor table under it, pushing Publications to Q6.
const YEARS_OF_EXPERIENCE_PATTERN = /years of experience/i;

export default class RmfApplicationDetails extends LightningElement {
    _recordId;
    details;
    error;
    isLoading = false;
    activeSection = 'nominee';
    activeBudgetTab = 'salary';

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
            this.details = await getRMFApplicationDetails({ proposalId: this._recordId });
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

    get isNominee() {
        return this.activeSection === 'nominee';
    }
    get isHost() {
        return this.activeSection === 'host';
    }
    get isProject() {
        return this.activeSection === 'project';
    }
    get isCv() {
        return this.activeSection === 'cv';
    }
    get isBudget() {
        return this.activeSection === 'budget';
    }
    get isSponsor() {
        return this.activeSection === 'sponsor';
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

    // Question numbers follow Display_Order__c ("2", "2.1", ...). Nested items (2.1) get an accent bar.
    mapQuestion(q, sectionKey, index, overrideNumber) {
        const lines = questionText(q.question).split('\n');
        const number = overrideNumber || String(q.displayOrder ?? index + 1);
        return {
            key: `${sectionKey}-${index}`,
            number,
            label: lines[0],
            detail: lines.slice(1).filter((l) => l.trim()).join(' '),
            isMandatory: q.isMandatory,
            isPicklist: q.dataType === 'Picklist',
            isNote: q.dataType === 'Note',
            isText: q.dataType !== 'Picklist' && q.dataType !== 'Note',
            blockClass: 'papf-field-block' + (number.includes('.') ? ' rmf-nested' : ''),
            answer: q.answer,
            yesClass: this.radioClass(q.answer === 'Yes'),
            noClass: this.radioClass(q.answer === 'No')
        };
    }

    // Heading and File items (the milestones heading / Gantt upload) are rendered separately.
    isDisplayable(q) {
        return q.dataType !== 'Heading' && q.dataType !== 'File';
    }


    // A sub-question (2.1, 2.2, ...) only shows while its parent Yes/No question (2) is answered Yes.
    withDependencies(items) {
        return items.filter((item) => {
            if (!item.number.includes('.')) {
                return true;
            }
            const parent = items.find((p) => p.number === item.number.split('.')[0]);
            return !parent || !parent.isPicklist || parent.answer === 'Yes';
        });
    }

    get hostQuestions() {
        return this.withDependencies(
            this.sectionQuestions('host')
                .filter((q) => this.isDisplayable(q))
                .map((q, i) => this.mapQuestion(q, 'host', i))
        );
    }

    get projectNote() {
        const note = this.sectionQuestions('project').find((q) => q.dataType === 'Note');
        return note ? questionText(note.question) : '';
    }

    get allProjectQuestions() {
        return this.withDependencies(
            this.sectionQuestions('project')
                .filter((q) => this.isDisplayable(q) && q.dataType !== 'Note')
                .map((q, i) => this.mapQuestion(q, 'project', i))
        );
    }

    // The "Describe the major milestones" question has no text answer - its answer is the milestones
    // table + Gantt below - so it is not listed as an (empty) question; milestoneHeader shows it above
    // the table instead.
    get projectQuestions() {
        return this.allProjectQuestions.filter((q) => !MILESTONE_QUESTION.test(q.label));
    }
    get milestoneQuestion() {
        return this.allProjectQuestions.find((q) => MILESTONE_QUESTION.test(q.label));
    }
    get milestoneHeader() {
        const q = this.milestoneQuestion;
        return q ? `Q${q.number}: ${q.label}` : 'Major milestones';
    }
    get milestoneRequired() {
        return !this.milestoneQuestion || !!this.milestoneQuestion.isMandatory;
    }

    // CV questionnaire items other than the Total years of experience question, which is shown
    // separately (Q5, with the supervisor table) between the career question and Publications.
    get cvOtherQuestions() {
        return this.sectionQuestions('cv').filter((q) => !YEARS_OF_EXPERIENCE_PATTERN.test(questionText(q.question)));
    }

    get cvBeforePublications() {
        return this.cvOtherQuestions
            .slice(0, CV_ITEMS_BEFORE_PUBLICATIONS)
            .map((q, i) => this.mapQuestion(q, 'cv', i, String(3 + i)));
    }

    get yearsNumber() {
        return 3 + this.cvBeforePublications.length;
    }

    get yearsQuestion() {
        const q = this.sectionQuestions('cv').find((item) => YEARS_OF_EXPERIENCE_PATTERN.test(questionText(item.question)));
        return q ? this.mapQuestion(q, 'cv', 'years', String(this.yearsNumber)) : null;
    }

    get showYearsBlock() {
        return !!this.yearsQuestion || this.hasSupervisedRows;
    }

    get publicationsNumber() {
        return this.yearsNumber + (this.yearsQuestion ? 1 : 0);
    }

    get cvAfterPublications() {
        return this.cvOtherQuestions
            .slice(CV_ITEMS_BEFORE_PUBLICATIONS)
            .map((q, i) => this.mapQuestion(q, 'cv-after', i, String(this.publicationsNumber + 1 + i)));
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

    // Exact lakh multiples read as "₹ 9 Lakh"; everything else as the full amount.
    formatCompact(value) {
        if (value === null || value === undefined) {
            return '—';
        }
        const amount = Number(value);
        if (amount >= LAKH && amount % LAKH === 0) {
            return `₹ ${amount / LAKH} Lakh`;
        }
        return this.formatMoney(amount);
    }

    // ---- Nominee ----
    get nominee() {
        const n = this.details?.nominee;
        if (!n) {
            return null;
        }
        return {
            ...n,
            birthdateLabel: this.formatDate(n.birthdate),
            fullName: [n.title, n.firstName, n.lastName].filter(Boolean).join(' ')
        };
    }

    // ---- Host ----
    get host() {
        return this.details?.host || {};
    }
    get hasHost() {
        return !!this.host.name;
    }

    // ---- Project: milestones + Gantt ----
    get hasMilestones() {
        return (this.details?.milestones || []).length > 0;
    }

    get milestoneRows() {
        return (this.details?.milestones || []).map((m, index) => ({
            key: `ms-${index}`,
            milestone: m.milestone,
            deliverables: m.deliverables,
            location: m.location,
            start: this.formatDate(m.startDate),
            end: this.formatDate(m.endDate)
        }));
    }

    get gantt() {
        const milestones = (this.details?.milestones || []).filter((m) => m.startDate && m.endDate);
        if (!milestones.length) {
            return { years: [], halves: [], months: [], rows: [], totalMonths: 0 };
        }
        const startYear = Math.min(...milestones.map((m) => new Date(m.startDate).getUTCFullYear()));
        const endYear = Math.max(
            startYear + MIN_GANTT_YEARS - 1,
            ...milestones.map((m) => new Date(m.endDate).getUTCFullYear())
        );
        const years = [];
        const halves = [];
        const months = [];
        for (let y = startYear; y <= endYear; y++) {
            years.push({ key: `y-${y}`, label: String(y) });
            halves.push({ key: `h1-${y}`, label: 'Jan – Jun' }, { key: `h2-${y}`, label: 'Jul – Dec' });
            MONTHS.forEach((label, m) => months.push({ key: `m-${y}-${m}`, label, year: y, month: m }));
        }
        const totalMonths = months.length;
        // Position on the timeline in (fractional) months, so a bar starts and ends on the actual
        // dates - same as the portal's Gantt - instead of filling whole month cells.
        const position = (value, inclusiveEnd) => {
            const d = new Date(value);
            const year = d.getUTCFullYear();
            const month = d.getUTCMonth();
            const daysInMonth = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
            const day = d.getUTCDate() - (inclusiveEnd ? 0 : 1);
            return (year - startYear) * 12 + month + day / daysInMonth;
        };
        const rows = milestones.map((m, index) => {
            const color = MILESTONE_COLORS[index % MILESTONE_COLORS.length];
            const from = position(m.startDate, false);
            const to = position(m.endDate, true);
            const left = (from / totalMonths) * 100;
            const width = (Math.max(to - from, 0.15) / totalMonths) * 100;
            return {
                key: `g-${index}`,
                label: m.milestone,
                dotStyle: `background:${color}`,
                barStyle: `left:${left.toFixed(3)}%;width:${width.toFixed(3)}%;background:${color}`,
                barTitle: `${m.milestone}: ${this.formatDate(m.startDate)} - ${this.formatDate(m.endDate)}`,
                trackStyle: `background-size:${(100 / years.length).toFixed(4)}% 100%, ${(100 / totalMonths).toFixed(4)}% 100%`
            };
        });
        return { years, halves, months, rows, totalMonths };
    }

    get ganttYears() {
        return this.gantt.years;
    }
    get ganttHalves() {
        return this.gantt.halves;
    }
    get ganttMonths() {
        return this.gantt.months;
    }
    get ganttMonthCount() {
        return this.gantt.totalMonths;
    }
    // Wide enough that every month stays readable; the card scrolls sideways beyond its width.
    get ganttTableStyle() {
        return `min-width:${140 + this.gantt.totalMonths * 18}px`;
    }
    get ganttRows() {
        return this.gantt.rows;
    }
    get hasGantt() {
        return this.gantt.rows.length > 0;
    }

    // ---- Applicant CV ----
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
            number: `Q2.${index + 1}`,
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
    get hasPublications() {
        return (this.details?.publications || []).length > 0;
    }
    get publicationRows() {
        return (this.details?.publications || []).map((p, index) => ({
            key: `pub-${index}`,
            number: `Q${this.publicationsNumber}.${index + 1}`,
            ...p
        }));
    }

    // ---- Budget (Salary / Training / Miscellaneous / Overall) ----
    get fellowshipBudget() {
        return this.details?.fellowshipBudget || {};
    }

    get budgetTabs() {
        return BUDGET_TABS.map((tab) => ({
            ...tab,
            className: 'rmf-budget-tab' + (this.activeBudgetTab === tab.key ? ' rmf-budget-tab_active' : '')
        }));
    }

    handleSelectBudgetTab(event) {
        this.activeBudgetTab = event.currentTarget.dataset.key;
    }

    get isSalaryTab() {
        return this.activeBudgetTab === 'salary';
    }
    get isTrainingTab() {
        return this.activeBudgetTab === 'training';
    }
    get isMiscTab() {
        return this.activeBudgetTab === 'misc';
    }
    get isOverallTab() {
        return this.activeBudgetTab === 'overall';
    }

    get budgetTotalAmount() {
        const b = this.fellowshipBudget;
        if (b.totalRequested !== null && b.totalRequested !== undefined) {
            return Number(b.totalRequested);
        }
        return Number(b.salaryTotal || 0) + Number(b.trainingTotal || 0) + Number(b.miscellaneousTotal || 0);
    }

    get budgetAvailabilityNote() {
        const remaining = MAX_BUDGET - this.budgetTotalAmount;
        const tail =
            remaining >= 0
                ? `${this.formatMoney(remaining)} still available.`
                : `exceeds the limit by ${this.formatMoney(-remaining)}.`;
        return `Maximum total budget ${this.formatCompact(MAX_BUDGET)} — ${tail}`;
    }

    get salaryRow() {
        const b = this.fellowshipBudget;
        return {
            year1: this.formatCompact(b.salaryYear1),
            year2: this.formatCompact(b.salaryYear2),
            year3: this.formatCompact(b.salaryYear3),
            total: this.formatCompact(b.salaryTotal)
        };
    }

    costRows(rows, prefix) {
        return (rows || []).map((r, index) => ({
            key: `${prefix}-${index}`,
            head: r.head,
            year1: this.formatMoney(r.year1),
            year2: this.formatMoney(r.year2),
            year3: this.formatMoney(r.year3),
            total: this.formatMoney(r.total)
        }));
    }

    get trainingRows() {
        return this.costRows(this.fellowshipBudget.trainingRows, 'trn');
    }
    get hasTraining() {
        return this.trainingRows.length > 0;
    }
    get miscellaneousRows() {
        return this.costRows(this.fellowshipBudget.miscellaneousRows, 'misc');
    }
    get hasMiscellaneous() {
        return this.miscellaneousRows.length > 0;
    }

    get overallRows() {
        const b = this.fellowshipBudget;
        return [
            { key: 'o-salary', label: 'A. Salary', value: this.formatCompact(b.salaryTotal), rowClass: '' },
            { key: 'o-training', label: 'B. Training', value: this.formatCompact(b.trainingTotal), rowClass: '' },
            { key: 'o-misc', label: 'C. Miscellaneous', value: this.formatCompact(b.miscellaneousTotal), rowClass: '' },
            { key: 'o-total', label: 'Total Budget', value: this.formatMoney(this.budgetTotalAmount), rowClass: 'rmf-strong' },
            { key: 'o-max', label: 'Maximum allowed', value: this.formatCompact(MAX_BUDGET), rowClass: '' }
        ];
    }

    // ---- Participants / attachments ----
    participantRows(list, prefix) {
        return (list || []).map((p, index) => ({
            ...p,
            key: `${prefix}-${index}`,
            heading: `${p.role || prefix} ${index + 1}`,
            fullName: [p.title, p.firstName, p.lastName].filter(Boolean).join(' '),
            documentLinks: (p.documents || []).map((d, i) => ({ key: `${prefix}-${index}-doc-${i}`, name: d.name, link: d.link })),
            hasDocuments: (p.documents || []).length > 0,
            uploadLabel: p.documentUploaded ? 'Submitted' : 'Pending',
            uploadClass: p.documentUploaded ? 'rmg-pill rmg-pill_yes' : 'rmg-pill rmg-pill_pending'
        }));
    }

    // Sponsor Details shows the Sponsor; any other participant association (e.g. Supervisor) is
    // listed under Additional Information with the additional participants.
    get sponsorRows() {
        return this.participantRows(
            (this.details?.sponsors || []).filter((p) => (p.role || '').toLowerCase() === 'sponsor'),
            'Sponsor'
        );
    }
    get hasSponsors() {
        return this.sponsorRows.length > 0;
    }
    get additionalRows() {
        const otherAssociations = (this.details?.sponsors || []).filter((p) => (p.role || '').toLowerCase() !== 'sponsor');
        return this.participantRows([...otherAssociations, ...(this.details?.additionalParticipants || [])], 'Participant');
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