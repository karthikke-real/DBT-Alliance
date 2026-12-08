import { LightningElement, api } from 'lwc';
import getRMGApplicationDetails from '@salesforce/apex/RMGApplicationDetailsController.getRMGApplicationDetails';

// Left-hand section list, matching the RMG application form. questionSection is the
// RM_Questionnaire__c.Section__c value whose questions belong on that page (null = no questionnaire).
const SECTIONS = [
    { key: 'host', label: 'Host Institute', questionSection: 'host institution details' },
    { key: 'cv', label: 'Applicant CV', questionSection: 'applicant cv' },
    { key: 'project', label: 'Project Details', questionSection: 'project details' },
    { key: 'budget', label: 'Budget' },
    { key: 'sponsor', label: 'Sponsor Details' },
    { key: 'additional', label: 'Additional Information' }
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

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const MILESTONE_COLORS = ['#5b6ee1', '#16a085', '#e67e22', '#c0392b', '#8e44ad', '#2c3e50'];
const MIN_GANTT_YEARS = 5;
const MILESTONE_QUESTION = /major milestones/i;
const TIME_COMMITMENT_QUESTION = /percentage of time commitment/i;

export default class RmgApplicationDetails extends LightningElement {
    _recordId;
    details;
    error;
    isLoading = false;
    activeSection = 'host';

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
            this.details = await getRMGApplicationDetails({ proposalId: this._recordId });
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

    get isProject() {
        return this.activeSection === 'project';
    }
    get isHost() {
        return this.activeSection === 'host';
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

    // ---- Questionnaire (Eligibility / Project / Host / CV) ----
    questionsFor(sectionKey) {
        const section = SECTIONS.find((s) => s.key === sectionKey);
        const wanted = section.questionSection;
        // Host questions are numbered from Display_Order__c ("2", "2.1", ...) so sub-questions keep
        // their own numbers; the other sections number by position.
        const useDisplayOrder = sectionKey === 'host';
        const items = (this.details?.questions || [])
            .filter((q) => (q.section || '').trim().toLowerCase() === wanted)
            .sort((a, b) => (a.displayOrder ?? 0) - (b.displayOrder ?? 0))
            .map((q, index) => {
                const lines = questionText(q.question).split('\n');
                const number = useDisplayOrder && q.displayOrder != null ? String(q.displayOrder) : String(index + 1);
                const isNested = number.includes('.');
                return {
                    key: `${sectionKey}-${index}`,
                    number,
                    displayOrder: q.displayOrder,
                    isNested,
                    blockClass: 'papf-field-block rmg-spaced' + (isNested ? ' rmg-nested' : ''),
                    label: lines[0],
                    detail: lines.slice(1).filter((l) => l.trim()).join(' '),
                    isMandatory: q.isMandatory,
                    isPicklist: q.dataType === 'Picklist',
                    answer: q.answer,
                    hasAnswer: !!q.answer,
                    yesClass: this.radioClass(q.answer === 'Yes'),
                    noClass: this.radioClass(q.answer === 'No')
                };
            });
        // A sub-question (2.1, 2.2, ...) only shows while its parent Yes/No question (2) is answered Yes.
        return items.filter((item) => {
            if (!item.isNested) {
                return true;
            }
            const parent = items.find((p) => p.number === item.number.split('.')[0]);
            return !parent || !parent.isPicklist || parent.answer === 'Yes';
        });
    }

    // The "Describe the major milestones" question has no text answer - its answer is the milestones
    // table + Gantt below - so it is not listed here (it used to show as an empty box followed by a
    // second "Describe the major milestones" heading); milestoneQuestion carries it to that block.
    get projectQuestions() {
        return this.questionsFor('project').filter((q) => !MILESTONE_QUESTION.test(q.label));
    }
    get milestoneQuestion() {
        return this.questionsFor('project').find((q) => MILESTONE_QUESTION.test(q.label));
    }
    get milestoneHeader() {
        const q = this.milestoneQuestion;
        return q ? `Q${q.number}: ${q.label}` : 'Describe the major milestones';
    }
    get milestoneRequired() {
        return !!this.milestoneQuestion?.isMandatory;
    }
    get hostQuestions() {
        return this.questionsFor('host');
    }
    // The supervised-experience table is shown right under the "Number of years of experience in
    // research management roles" question (falls back to the last CV question if that one is missing).
    get cvQuestions() {
        const questions = this.questionsFor('cv');
        let anchor = questions.findIndex((q) => /years of experience/i.test(q.label));
        if (anchor < 0) {
            anchor = questions.length - 1;
        }
        return questions.map((q, index) => {
            // Numbered like the portal: the questionnaire's own order (3, 4, 5 ... "Q7"), not 1..n.
            const order = q.displayOrder != null ? q.displayOrder : q.number;
            const isTimeCommitment = TIME_COMMITMENT_QUESTION.test(q.label);
            const time = isTimeCommitment ? this.timeCommitment(q.answer) : null;
            return {
                ...q,
                heading: isTimeCommitment ? `Q${order}: ${q.label}` : `${order}. ${q.label}`,
                // The (A)/(B)/(C) legend is replaced by the labelled rows below.
                detail: time ? '' : q.detail,
                isTimeCommitment: !!time,
                timeRows: time ? time.rows : [],
                timeSummary: time ? time.summary : '',
                timeSummaryClass: time ? time.summaryClass : '',
                showSupervisedTable: index === anchor && this.hasSupervisedRows
            };
        });
    }

    // The saved answer of the time-commitment question is an HTML table (Description | Hours) with
    // (A) total, (B) other responsibilities, (C) project. The portal shows it as total (no letter),
    // (A) other responsibilities, (B) project + a percentage check, so the same is rebuilt here.
    timeCommitment(answer) {
        const rows = [];
        const rowPattern = /<tr[^>]*>\s*<td[^>]*>([\s\S]*?)<\/td>\s*<td[^>]*>([\s\S]*?)<\/td>\s*<\/tr>/gi;
        let match = rowPattern.exec(answer || '');
        while (match) {
            const label = match[1].replace(/<[^>]+>/g, '').replace(/^\s*\([A-Z]\)\s*/, '').trim();
            const hours = match[2].replace(/<[^>]+>/g, '').trim();
            const letter = rows.length === 0 ? '' : `(${String.fromCharCode(64 + rows.length)}) `;
            rows.push({
                key: `time-${rows.length}`,
                label: `${letter}${label}`,
                hours,
                blockClass: rows.length === 0 ? 'papf-field-block rmg-spaced' : 'papf-field-block rmg-nested'
            });
            match = rowPattern.exec(answer);
        }
        if (rows.length !== 3) {
            return null;
        }
        const total = Number(rows[0].hours);
        const used = Number(rows[1].hours) + Number(rows[2].hours);
        let summary = '';
        let summaryClass = '';
        if (total > 0 && !Number.isNaN(used)) {
            const percent = (used / total) * 100;
            const ok = percent >= 80 && percent <= 100;
            summary = `(A) + (B) = ${used} of ${total} hrs · ${percent.toFixed(1)}% — ${
                ok ? 'within' : 'outside'
            } the required 80–100%`;
            summaryClass = 'rmg-pill ' + (ok ? 'rmg-pill_yes' : 'rmg-pill_pending');
        }
        return { rows, summary, summaryClass };
    }

    // ---- Dates / numbers ----
    formatDate(value) {
        if (!value) {
            return '';
        }
        const parsed = new Date(value);
        return parsed.toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: '2-digit', timeZone: 'UTC' });
    }

    formatMoney(value) {
        if (value === null || value === undefined) {
            return '—';
        }
        return '₹ ' + Number(value).toLocaleString('en-IN');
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

    // ---- Host ----
    get host() {
        return this.details?.host || {};
    }
    get hasHost() {
        return !!this.host.name;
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
            isCurrentlyWorking: e.isCurrentlyWorking
        }));
    }
    // Education rows carrying a Supervisor belong to the supervised-experience table (Start / End /
    // Qualification / Subject / Institution / Supervisor); the rest are the Education cards.
    get hasEducation() {
        return this.educationRows.length > 0;
    }
    get educationRows() {
        return (this.details?.education || [])
            .filter((e) => !e.supervisor)
            .map((e, index) => ({
            key: `edu-${index}`,
            number: `2.${index + 1}`,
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
    get hasPublications() {
        return (this.details?.publications || []).length > 0;
    }
    get publicationRows() {
        return (this.details?.publications || []).map((p, index) => ({
            key: `pub-${index}`,
            number: `6.${index + 1}`,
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
            documentLinks: (p.documents || []).map((d, i) => ({ key: `${prefix}-${index}-doc-${i}`, name: d.name, link: d.link })),
            hasDocuments: (p.documents || []).length > 0,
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