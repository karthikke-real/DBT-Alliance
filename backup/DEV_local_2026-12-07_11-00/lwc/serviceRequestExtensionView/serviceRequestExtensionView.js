import { LightningElement, api } from 'lwc';
import getExtensionDetails from '@salesforce/apex/ServiceRequestApprovalController.getExtensionDetails';
import getDocuments from '@salesforce/apex/ServiceRequestApprovalController.getDocuments';

const DASH = '—';
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const BAR_COLORS = ['#4f46e5', '#0d9488', '#d97706', '#7c3aed', '#0891b2', '#65a30d'];

// 'YYYY-MM-DD' -> { y, m (0-11), d }, without any time zone shift
const parseDate = (iso) => {
    if (!iso) return null;
    const [y, m, d] = String(iso).slice(0, 10).split('-').map(Number);
    return y ? { y, m: m - 1, d } : null;
};
const daysIn = (y, m) => new Date(y, m + 1, 0).getDate();
const monthIndex = (p) => p.y * 12 + p.m;
const fmtDate = (iso) => {
    const p = parseDate(iso);
    return p ? `${String(p.d).padStart(2, '0')}/${String(p.m + 1).padStart(2, '0')}/${p.y}` : DASH;
};
const fmtMoney = (v) => (v === undefined || v === null ? DASH : Number(v).toLocaleString('en-IN'));

export default class ServiceRequestExtensionView extends LightningElement {
    @api requestId;
    @api requestName;
    @api proposalId;
    @api requestType;

    isLoading = true;
    error;
    details;
    documents = [];

    connectedCallback() {
        this.load();
    }

    async load() {
        this.isLoading = true;
        this.error = undefined;
        try {
            const [details, docs] = await Promise.all([
                getExtensionDetails({ serviceRequestId: this.requestId }),
                getDocuments({ serviceRequestId: this.requestId })
            ]);
            this.details = details;
            this.documents = docs || [];
        } catch (e) {
            this.error = e?.body?.message || e?.message || 'Unable to load the request details.';
        } finally {
            this.isLoading = false;
        }
    }

    get title() {
        return this.requestName ? `View Service Request: ${this.requestName}` : 'View Service Request';
    }
    get proposalDisplay() {
        return this.proposalId || this.details?.proposalId || DASH;
    }
    get typeDisplay() {
        return this.requestType || DASH;
    }
    get hasDetails() {
        return !!this.details;
    }
    get proposalEnd() {
        return fmtDate(this.details?.proposalEndDate);
    }
    get extensionTo() {
        return fmtDate(this.details?.extensionRequestedTo);
    }
    get bannerText() {
        return this.details?.extensionRequestedTo ? `extension to ${this.extensionTo}.` : '';
    }
    get justificationOfExtension() {
        return this.details?.justificationOfExtension;
    }
    get explanationForDelay() {
        return this.details?.explanationForDelay;
    }
    get transitionPlan() {
        return this.details?.transitionPlan;
    }
    get justification() {
        return this.details?.justification;
    }
    get fundYes() {
        return this.details?.fundReallocation === 'Yes';
    }
    get fundNo() {
        return this.details?.fundReallocation === 'No';
    }
    get fundYesClass() {
        return 'ev-radio' + (this.fundYes ? ' ev-radio_on' : '');
    }
    get fundNoClass() {
        return 'ev-radio' + (this.fundNo ? ' ev-radio_on' : '');
    }

    // ---- tables ----
    get milestones() {
        return (this.details?.milestones || []).map((m) => ({
            id: m.id,
            milestone: m.milestone || DASH,
            deliverables: m.deliverables || DASH,
            start: fmtDate(m.startDate),
            end: fmtDate(m.endDate),
            location: m.location || DASH
        }));
    }
    get hasMilestones() {
        return this.milestones.length > 0;
    }
    get patents() {
        return (this.details?.patents || []).map((p) => ({
            id: p.id,
            title: p.title || DASH,
            inventors: p.inventors || DASH,
            agency: p.grantingAgency || DASH,
            number: p.patentNumber || DASH,
            filing: fmtDate(p.filingDate),
            granted: fmtDate(p.grantedDate),
            status: p.status || DASH
        }));
    }
    get hasPatents() {
        return this.patents.length > 0;
    }
    get publications() {
        return (this.details?.publications || []).map((p) => ({
            id: p.id,
            title: p.title || DASH,
            role: p.applicantRole || DASH,
            citations: p.citations === undefined || p.citations === null ? DASH : p.citations,
            authors: p.authorNames || DASH,
            journal: p.journalName || DASH,
            pmid: p.pmid || DASH
        }));
    }
    get hasPublications() {
        return this.publications.length > 0;
    }
    get hasResearchOutput() {
        return this.hasPatents || this.hasPublications;
    }
    get finance() {
        return (this.details?.financialSupport || []).map((f, i) => ({
            key: `${i}-${f.financeHead}`,
            head: f.financeHead || DASH,
            estimated: fmtMoney(f.estimatedExpTillCurrentEndDate),
            projected: fmtMoney(f.projectExpExtensionPeriod)
        }));
    }
    get hasFinance() {
        return this.finance.length > 0;
    }

    // ---- work plan: one column per aim, one row per month ----
    get monthLabel() {
        const end = parseDate(this.details?.proposalEndDate);
        return (n) => {
            if (!end) return '';
            const idx = monthIndex(end) + 1 + (n - 1); // the extension starts the month after the proposal end date
            return `${MONTHS[((idx % 12) + 12) % 12]} ${Math.floor(idx / 12)}`;
        };
    }
    get aimHeaders() {
        return (this.details?.aims || []).map((a, i) => ({ key: a.id || `aim-${i}`, text: a.aim || `Aim ${i + 1}` }));
    }
    get hasAims() {
        return this.aimHeaders.length > 0;
    }
    get planRows() {
        const aims = this.details?.aims || [];
        const months = new Set();
        aims.forEach((a) => (a.months || []).forEach((m) => months.add(Number(m.month))));
        const label = this.monthLabel;
        return [...months]
            .sort((a, b) => a - b)
            .map((n) => ({
                key: `m-${n}`,
                label: `Month ${n}`,
                sub: label(n),
                cells: aims.map((a, i) => ({
                    key: `${n}-${a.id || i}`,
                    text: ((a.months || []).find((m) => Number(m.month) === n) || {}).description || ''
                }))
            }));
    }

    // ---- Gantt: bars are positioned in percent of the whole range, so the chart stretches with the popup ----
    get gantt() {
        const d = this.details;
        if (!d) return null;
        const items = (d.milestones || []).filter((m) => parseDate(m.startDate) && parseDate(m.endDate));
        if (!items.length) return null;
        const extTo = parseDate(d.extensionRequestedTo);
        let minIdx = Infinity;
        let maxIdx = -Infinity;
        items.forEach((m) => {
            minIdx = Math.min(minIdx, monthIndex(parseDate(m.startDate)));
            maxIdx = Math.max(maxIdx, monthIndex(parseDate(m.endDate)));
        });
        if (extTo) maxIdx = Math.max(maxIdx, monthIndex(extTo));
        minIdx = Math.floor(minIdx / 12) * 12; // whole years, like the form
        maxIdx = Math.floor(maxIdx / 12) * 12 + 11;
        const total = maxIdx - minIdx + 1;

        const pos = (p) => ((monthIndex(p) - minIdx + (p.d - 1) / daysIn(p.y, p.m)) / total) * 100;
        const posEnd = (p) => ((monthIndex(p) - minIdx + p.d / daysIn(p.y, p.m)) / total) * 100;
        const bar = (from, to, color, cls, title) => {
            const l = pos(from);
            const w = Math.max(posEnd(to) - l, 0.6);
            return { cls, title, style: `left:${l}%;width:${w}%;background:${color}` };
        };

        const years = [];
        const months = [];
        for (let i = 0; i < total; i++) {
            const idx = minIdx + i;
            const y = Math.floor(idx / 12);
            if (!years.length || years[years.length - 1].year !== y) years.push({ key: `y${y}`, year: y, months: 0 });
            years[years.length - 1].months++;
            months.push({ key: `mo${idx}`, label: MONTHS[idx % 12] });
        }
        years.forEach((y) => (y.style = `flex:${y.months} 1 0`));

        const rows = items.map((m, i) => {
            const s = parseDate(m.startDate);
            const e = parseDate(m.endDate);
            const bars = [bar(s, e, BAR_COLORS[i % BAR_COLORS.length], 'ev-bar', `${m.milestone}: ${fmtDate(m.startDate)} - ${fmtDate(m.endDate)}`)];
            if (extTo && monthIndex(extTo) * 40 + extTo.d > monthIndex(e) * 40 + e.d) {
                // the extension: from where the milestone ends to the requested date
                bars.push(bar(e, extTo, '#b5173f', 'ev-bar ev-bar_ext', `Extension to ${fmtDate(d.extensionRequestedTo)}`));
            }
            bars.forEach((b, j) => (b.key = `b${i}-${j}`));
            return { key: m.id || `g${i}`, name: m.milestone || `Milestone ${i + 1}`, dotStyle: `background:${BAR_COLORS[i % BAR_COLORS.length]}`, bars };
        });
        return {
            years,
            months,
            rows,
            trackStyle: `min-width:${Math.max(total * 26, 320)}px`,
            gridStyle: `background-size:${100 / total}% 100%`
        };
    }
    get hasGantt() {
        return !!this.gantt;
    }

    // ---- letters / documents, grouped by the question they were uploaded against ----
    get documentGroups() {
        const groups = [];
        (this.documents || []).forEach((doc) => {
            const title = doc.title || 'Documents';
            let g = groups.find((x) => x.title === title);
            if (!g) {
                g = { key: `g-${groups.length}`, title, files: [] };
                groups.push(g);
            }
            g.files.push({ id: doc.id, name: doc.name || DASH, url: doc.url, hasUrl: !!doc.url });
        });
        return groups;
    }
    get hasDocuments() {
        return this.documentGroups.length > 0;
    }

    handleOpenDocument(event) {
        const url = event.currentTarget.dataset.url;
        if (url) window.open(url, '_blank', 'noopener');
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}
