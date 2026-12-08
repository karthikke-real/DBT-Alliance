import { LightningElement, api } from 'lwc';
import getBudget from '@salesforce/apex/CollaborativeApplicationFormController.getBudget';

// Same order and labels as BUDGET_SECTIONS in the applicant portal (budgetSections.js).
// Which tabs a scheme shows, and their letters, follow budgetPolicy.js (see policyTabs()).
const BASE_TABS = [
    { key: 'pi', label: 'Salaries for PIs' },
    { key: 'staff', label: 'Support staff and their salary justification' },
    { key: 'internship', label: 'Internship Training Support' },
    { key: 'faculty', label: 'Capacity building/faculty training' },
    { key: 'materials', label: 'Materials and Consumables' },
    { key: 'equipment', label: 'Equipment purchases' },
    { key: 'access', label: 'Access charges' },
    { key: 'animals', label: 'Animals' },
    { key: 'travel', label: 'Travel costs' },
    { key: 'misc', label: 'Miscellaneous' },
    { key: 'flexible', label: 'Flexible Funding Allowance' },
    { key: 'overall', label: 'Overall Budget' }
];

// budgetPolicy.js: CCG / CDG have no capacity building tab, CDG no internship tab, and the
// Animals tab is hidden when the Animal Experiments answer is "No".
function policyTabs(scheme, animalWorkAnswer) {
    return BASE_TABS.filter(
        (tab) =>
            !((scheme === 'ccg' || scheme === 'cdg') && tab.key === 'faculty') &&
            !(scheme === 'cdg' && tab.key === 'internship') &&
            !(animalWorkAnswer === 'No' && ['mcg', 'ccg', 'cdg'].includes(scheme) && tab.key === 'animals')
    ).map((tab, index) => ({ ...tab, letter: String.fromCharCode(65 + index) }));
}

const POLICY = {
    mcg: { capCrore: 10, flexibleCap: 2000000 },
    ccg: { capCrore: 4, flexibleCap: 1000000 },
    cdg: { capCrore: 2, flexibleCap: 1000000 }
};

const ANIMAL_SUB_TABS = [
    { key: 'purchase', label: 'Animal Purchase', max: 10 },
    { key: 'maintenance', label: 'Animal Maintenance', max: 10 },
    { key: 'experimental', label: 'Experimental Procedures', max: 10 },
    { key: 'associated', label: 'Associated Costs', max: 5 }
];

const YEAR_LABELS = ['Year 1', 'Year 2', 'Year 3', 'Year 4', 'Year 5'];

const num = (value) => Number(value) || 0;
const fmt = (value) => num(value).toLocaleString('en-IN');
const fmtInr = (value) => num(value).toLocaleString('en-IN', { maximumFractionDigits: 2 });
const cents = (value) => Math.round(num(value) * 100);
const sum = (values) => values.reduce((total, value) => total + num(value), 0);

/*
 * 9. Budget and Justification - read-only staff view of BudgetJustification.jsx.
 * Tabs A-K show the saved amounts; L (Overall Budget) is totalled here with the
 * same rules as summarizeYearlyBudget() in the applicant portal.
 */
export default class CollaborativeApplicationFormBudget extends LightningElement {
    @api heading = '9. Budget and Justification';
    @api scheme = 'mcg';
    _recordId;
    budget;
    isLoading = false;
    error;
    activeTab = 'pi';
    activeAnimalTab = 'purchase';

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
            this.budget = await getBudget({ proposalId: this._recordId });
        } catch (e) {
            this.budget = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load the budget.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.budget;
    }

    get schemeKey() {
        return String(this.scheme || 'mcg').toLowerCase();
    }

    get policy() {
        return POLICY[this.schemeKey] || POLICY.mcg;
    }

    get policyTabList() {
        return policyTabs(this.schemeKey, this.budget?.animalWorkAnswer);
    }

    // Grant duration from the Scheme Item (1-5); budget tables show only these years.
    get yearCount() {
        const count = Number(this.budget?.yearCount);
        return count >= 1 && count <= 5 ? count : 5;
    }

    get yearColspan() {
        return this.yearCount + 2;
    }

    get noLead() {
        return !this.budget?.leadAssociationId;
    }

    get showMainYearHeading() {
        return !this.isAnimals;
    }

    handleRetry() {
        this.load();
    }

    /* ---------------- tab bar ---------------- */

    get tabs() {
        return this.policyTabList.map((tab) => ({
            ...tab,
            text: tab.letter + '. ' + tab.label,
            tabClass: 'cab-tab' + (tab.key === this.activeTab ? ' cab-tab_active' : '')
        }));
    }

    handleTab(event) {
        this.activeTab = event.currentTarget.dataset.key;
    }

    get isPi() {
        return this.activeTab === 'pi';
    }
    get isTraining() {
        return this.activeTab === 'internship' || this.activeTab === 'faculty';
    }
    get isEquipment() {
        return this.activeTab === 'equipment';
    }
    get isAnimals() {
        return this.activeTab === 'animals';
    }
    get isTravel() {
        return this.activeTab === 'travel';
    }
    get isFlexible() {
        return this.activeTab === 'flexible';
    }
    get isOverall() {
        return this.activeTab === 'overall';
    }
    get showYearTable() {
        return (
            ['staff', 'materials', 'access', 'misc'].includes(this.activeTab) ||
            (this.isAnimals && this.activeAnimalTab === 'associated')
        );
    }
    get showAnimalCostTable() {
        return this.isAnimals && this.activeAnimalTab !== 'associated';
    }

    /* ---------------- shared pieces ---------------- */

    get yearHeaders() {
        return YEAR_LABELS.slice(0, this.yearCount).map((label) => ({ key: label, label: label + ' (INR)' }));
    }

    justification(label, html) {
        return { label, value: html };
    }

    /* ---------------- A. Salaries for PIs ---------------- */

    get piView() {
        const rows = (this.budget?.piSalaries || []).map((pi) => ({
            key: pi.associationId,
            investigator: pi.name + ' — ' + (pi.institution || 'Institution not provided'),
            cells: (pi.years || []).slice(0, this.yearCount).map((value, index) => ({
                key: index,
                value: value === null || value === undefined ? '' : num(value).toLocaleString('en-IN', { minimumFractionDigits: 0, maximumFractionDigits: 2 })
            })),
            total: num(sum((pi.years || []).slice(0, this.yearCount))).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 })
        }));
        return {
            title: 'A. Salaries for PIs',
            intro: 'Please indicate the salary that is being requested as part of this application.',
            rows,
            noRows: rows.length === 0,
            justification: this.justification('Justification (200 words)', this.budget?.piJustification)
        };
    }

    /* ---------------- B, E, G, J (+ H associated costs): label + 5 years ---------------- */

    get yearView() {
        const b = this.budget || {};
        let config;
        if (this.activeTab === 'staff') {
            config = {
                heading: 'Project Staff',
                firstLabel: 'Job Title',
                rows: b.staff,
                justification: this.justification('Staff and their Salary Justification (Max 400 words)', b.staffJustification)
            };
        } else if (this.activeTab === 'materials') {
            config = {
                heading: 'Materials & Consumables',
                firstLabel: 'Materials & Consumables Title',
                rows: b.materials,
                justification: this.justification('Materials & Consumables Justification (Max 500 words)', b.materialsJustification)
            };
        } else if (this.activeTab === 'access') {
            config = {
                heading: 'Access Charges',
                firstLabel: 'Access charge for:',
                rows: b.accessCharges,
                justification: this.justification('Access Charges Justification (Max 500 words)', b.accessChargesJustification)
            };
        } else if (this.activeTab === 'misc') {
            config = {
                heading: 'Miscellaneous',
                firstLabel: 'Item description',
                rows: b.miscellaneous,
                justification: this.justification('Miscellaneous Justification (Max 500 words)', b.miscellaneousJustification)
            };
        } else {
            config = {
                heading: 'Associated Costs Details',
                firstLabel: 'Description',
                rows: b.animalAssociatedCosts,
                justification: this.justification('Animal Costs Justification (Max 500 words)', b.animalAssociatedJustification)
            };
        }
        const rows = (config.rows || []).map((row) => ({
            key: row.recordId,
            label: row.label,
            cells: (row.years || []).slice(0, this.yearCount).map((value, index) => ({ key: index, value: fmt(value) })),
            total: fmt(sum((row.years || []).slice(0, this.yearCount)))
        }));
        const columnTotals = YEAR_LABELS.slice(0, this.yearCount).map((label, index) =>
            fmt(sum((config.rows || []).map((row) => (row.years || [])[index])))
        );
        return {
            heading: config.heading,
            firstLabel: config.firstLabel,
            rows,
            noRows: rows.length === 0,
            hasRows: rows.length > 0,
            totalCells: columnTotals.map((value, index) => ({ key: index, value })),
            grandTotal: fmt(sum((config.rows || []).map((row) => sum((row.years || []).slice(0, this.yearCount))))),
            justification: config.justification
        };
    }

    /* ---------------- C, D. Training ---------------- */

    get trainingView() {
        const internship = this.activeTab === 'internship';
        const source = internship ? this.budget?.internships : this.budget?.facultyTraining;
        const participant = internship ? 'interns' : 'faculty';
        return {
            title: internship ? 'C. Internship Training Support' : 'D. Capacity building/faculty training',
            countLabel: 'Number of ' + participant,
            rows: (source || []).map((row) => ({
                key: row.recordId,
                count: row.count === null || row.count === undefined ? '' : String(row.count),
                institution: row.institution,
                months: row.months === null || row.months === undefined ? '' : String(row.months),
                year: row.year,
                cost: row.cost === null || row.cost === undefined ? '' : fmtInr(row.cost)
            })),
            noRows: (source || []).length === 0,
            justification: this.justification(
                'Justification for costing (200 words)',
                internship ? this.budget?.internshipJustification : this.budget?.facultyTrainingJustification
            )
        };
    }

    /* ---------------- F. Equipment ---------------- */

    equipmentTotal(row) {
        return num(row.costPerItem) * num(row.quantity) + num(row.maintenance) - num(row.contribution);
    }

    get equipmentView() {
        const source = this.budget?.equipment || [];
        return {
            rows: source.map((row) => ({
                key: row.recordId,
                name: row.name,
                year: row.yearRequired,
                quantity: fmt(row.quantity),
                costPerItem: fmt(row.costPerItem),
                maintenance: fmt(row.maintenance),
                contribution: fmt(row.contribution),
                total: fmt(this.equipmentTotal(row))
            })),
            noRows: source.length === 0,
            hasRows: source.length > 0,
            grandTotal: fmt(sum(source.map((row) => this.equipmentTotal(row)))),
            justification: this.justification('Equipment Justification (Max 500 words)', this.budget?.equipmentJustification)
        };
    }

    /* ---------------- H. Animals ---------------- */

    get animalTabs() {
        return ANIMAL_SUB_TABS.map((tab) => ({
            ...tab,
            text: tab.label + (tab.key === this.activeAnimalTab ? ' (Max ' + tab.max + ')' : ''),
            tabClass: 'cab-subtab' + (tab.key === this.activeAnimalTab ? ' cab-subtab_active' : '')
        }));
    }

    handleAnimalTab(event) {
        this.activeAnimalTab = event.currentTarget.dataset.key;
    }

    get animalCostView() {
        const kind = this.activeAnimalTab;
        const source = this.budget?.animalCosts || [];
        const pick = (row) => {
            if (kind === 'purchase') {
                return { cost: row.purchaseCost, year: row.purchaseYear, place: row.purchaseSource };
            }
            if (kind === 'maintenance') {
                return { cost: row.maintenanceCost, year: row.maintenanceYear, place: row.maintenanceInstitute };
            }
            return { cost: row.procedureCost, year: row.procedureYear, place: row.procedureInstitute };
        };
        const total = (row) => num(pick(row).cost) * num(row.noOfAnimals);
        const headings = {
            purchase: { title: 'Animal Purchase Details', place: 'Source of Supply', justification: this.budget?.animalPurchaseJustification },
            maintenance: { title: 'Animal Maintenance Details', place: 'Institute/place', justification: this.budget?.animalMaintenanceJustification },
            experimental: { title: 'Experimental Procedures Details', place: 'Institute/place', justification: this.budget?.animalProcedureJustification }
        }[kind];
        return {
            title: headings.title,
            placeLabel: headings.place,
            rows: source.map((row) => ({
                key: row.recordId,
                species: row.species || '-',
                strain: row.strain || '-',
                cost: fmt(pick(row).cost),
                year: pick(row).year,
                place: pick(row).place,
                number: String(num(row.noOfAnimals)),
                total: fmt(total(row))
            })),
            noRows: source.length === 0,
            hasRows: source.length > 0,
            grandTotal: fmt(sum(source.map(total))),
            justification: this.justification('Animal Costs Justification (Max 500 words)', headings.justification)
        };
    }

    /* ---------------- I. Travel ---------------- */

    // Travel is stored year-wise on the lead's association (Travel_to_Meeting_Cost_Year1..5__c, sent as
    // budget.travelYears). The single Travel_to_Meetings_Year__c / Travel_to_Meetings_Cost__c pair is only
    // used as a fallback when no yearly amount exists.
    get travelEntries() {
        const b = this.budget || {};
        const entries = [];
        (b.travelYears || []).forEach((value, index) => {
            if (num(value) !== 0) {
                entries.push({ year: index + 1, amount: num(value) });
            }
        });
        if (!entries.length && num(b.travelCost) !== 0 && b.travelYear) {
            entries.push({ year: Number(String(b.travelYear).replace(/\D/g, '')), amount: num(b.travelCost) });
        }
        return entries;
    }

    get travelView() {
        const entries = this.travelEntries;
        const total = sum(entries.map((entry) => entry.amount));
        const rows = entries.length
            ? entries.map((entry) => ({ key: 'travel-' + entry.year, year: 'Year ' + entry.year, total: fmtInr(entry.amount) }))
            : [{ key: 'travel-empty', year: '', total: '' }];
        return {
            rows,
            overCap: total > 700000,
            justification: this.justification('Travel to Meetings Justification (Max 100 words)', this.budget?.travelJustification)
        };
    }

    /* ---------------- Flexible funding ---------------- */

    // Mirrors FlexibleBudget.jsx: the automatically allocated allowance per grant year.
    get flexibleView() {
        const b = this.budget || {};
        const cap = this.policy.flexibleCap;
        const perYear = (b.flexibleYears || []).slice(0, this.yearCount).map(num);
        const total = sum(perYear.map(cents)) / 100;
        const overCap = num(b.flexibleTotal) > cap || total > cap;
        return {
            headers: YEAR_LABELS.slice(0, this.yearCount).map((label) => ({ key: label, label })),
            allowance: perYear.map((value, index) => ({ key: index, value: fmtInr(value) })),
            allowanceTotal: fmtInr(total),
            cap: fmtInr(cap),
            capLakh: cap / 100000,
            durationNote: 'Grant duration: ' + this.yearCount + ' years. The allowance is automatically allocated; no user input is required.',
            overCap,
            capMessage: 'Flexible funding must not exceed INR ' + cap.toLocaleString('en-IN') + '.',
            capClass: 'cab-cap-value' + (overCap ? ' cab-cap-value_over' : '')
        };
    }

    get flexibleIntro() {
        return (
            'India Alliance recognizes that unanticipated costs might arise during the tenure of the project. ' +
            'Therefore, in addition to the requested costs, contingency funds called Flexible Funding Allowance ' +
            'till the upper limit of INR ' + this.flexibleView.capLakh + ' lakh may be requested.'
        );
    }

    /* ---------------- Overall budget ---------------- */

    // Amount placed in each grant year, in paise; null when a year is invalid.
    // Years beyond the grant duration are excluded, as in the applicant portal.
    placeByYear(entries) {
        const years = [0, 0, 0, 0, 0];
        for (const [year, amount] of entries) {
            if (!amount) {
                continue;
            }
            const index = Number(year);
            if (!Number.isInteger(index) || index < 1 || index > 5) {
                return null;
            }
            if (index <= this.yearCount) {
                years[index - 1] += amount;
            }
        }
        return years;
    }

    sumYearRows(rows) {
        const years = [0, 0, 0, 0, 0];
        (rows || []).forEach((row) =>
            (row.years || []).forEach((value, index) => {
                if (index < this.yearCount) {
                    years[index] += cents(value);
                }
            })
        );
        return years;
    }

    get sectionAmounts() {
        const b = this.budget || {};
        const animalEntries = [];
        (b.animalCosts || []).forEach((row) => {
            animalEntries.push([row.purchaseYear, cents(num(row.purchaseCost) * num(row.noOfAnimals))]);
            animalEntries.push([row.maintenanceYear, cents(num(row.maintenanceCost) * num(row.noOfAnimals))]);
            animalEntries.push([row.procedureYear, cents(num(row.procedureCost) * num(row.noOfAnimals))]);
        });
        const animalsPlaced = this.placeByYear(animalEntries);
        const associated = this.sumYearRows(b.animalAssociatedCosts);

        const byKey = {
            pi: this.sumYearRows((b.piSalaries || []).map((pi) => ({ years: pi.years }))),
            staff: this.sumYearRows(b.staff),
            internship: this.placeByYear((b.internships || []).map((row) => [row.year, cents(row.cost)])),
            faculty: this.placeByYear((b.facultyTraining || []).map((row) => [row.year, cents(row.cost)])),
            materials: this.sumYearRows(b.materials),
            equipment: this.placeByYear((b.equipment || []).map((row) => [row.yearRequired, Math.round(this.equipmentTotal(row) * 100)])),
            access: this.sumYearRows(b.accessCharges),
            animals: animalsPlaced ? animalsPlaced.map((value, index) => value + associated[index]) : null,
            travel: this.placeByYear(this.travelEntries.map((entry) => [String(entry.year), cents(entry.amount)])),
            misc: this.sumYearRows(b.miscellaneous),
            flexible: (b.flexibleYears || []).map((value, index) => (index < this.yearCount ? cents(value) : 0))
        };
        return this.policyTabList.slice(0, -1).map((tab) => {
            const years = byKey[tab.key];
            return {
                key: tab.key,
                label: tab.letter + '. ' + tab.label,
                years: years && years.length === 5 ? years : null,
                cents: years && years.length === 5 ? sum(years) : null
            };
        });
    }

    sumRows(rows) {
        return Array.from({ length: 5 }, (value, index) =>
            rows.some((row) => !row.years || row.years[index] === null) ? null : sum(rows.map((row) => row.years[index]))
        );
    }

    // budgetOverheads.js: the scheme's additional percentage per year, rounded so the years add up
    // to the rounded total.
    overheadYears(directYears, percent) {
        const rate = percent / 100;
        const overhead = directYears.map((value) => (value === null ? null : Math.round(value * rate)));
        if (directYears.some((value) => value === null)) {
            return overhead;
        }
        let difference = Math.round(sum(directYears) * rate) - sum(overhead);
        if (difference > 0) {
            let last = 0;
            directYears.forEach((value, index) => {
                if (value > 0) {
                    last = index;
                }
            });
            overhead[last] += difference;
        } else {
            for (let index = overhead.length - 1; index >= 0 && difference < 0; index--) {
                const reduction = Math.min(overhead[index], -difference);
                overhead[index] -= reduction;
                difference += reduction;
            }
        }
        return overhead;
    }

    // Year-wise amount: dash for zero, "Not available" when data is missing.
    summaryMoney(value) {
        if (value === null || value === undefined) {
            return 'Not available';
        }
        return value === 0 ? '-' : (value / 100).toLocaleString('en-IN', { maximumFractionDigits: 2 });
    }

    totalsMoney(value) {
        if (value === null || value === undefined) {
            return 'Not available';
        }
        return (value / 100).toLocaleString('en-IN', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
    }

    cellsFor(years, total, format) {
        return [...Array.from({ length: this.yearCount }, (value, index) => (years ? years[index] : null)), total].map(
            (value, index) => ({ key: index, value: format.call(this, value) })
        );
    }

    get overallView() {
        const percent = num(this.budget?.overheadPercent);
        const amounts = this.sectionAmounts;
        const baseYears = this.sumRows(amounts);
        const baseCents = amounts.some((row) => row.cents === null) ? null : sum(amounts.map((row) => row.cents));
        const additionalYears = this.overheadYears(baseYears, percent);
        const additionalCents = baseCents === null ? null : Math.round((baseCents * percent) / 100);
        const grandYears = baseYears.map((value, index) =>
            value === null || additionalYears[index] === null ? null : value + additionalYears[index]
        );
        const grandCents = baseCents === null ? null : baseCents + additionalCents;

        const capRupees =
            this.budget?.budgetCap !== null && this.budget?.budgetCap !== undefined
                ? num(this.budget.budgetCap)
                : this.policy.capCrore * 10000000;
        const overBudgetCap = grandCents !== null && grandCents > capRupees * 100;
        const overPolicyCap = grandCents !== null && grandCents > this.policy.capCrore * 10000000 * 100;

        const summaryRows = amounts.map((row) => ({
            key: row.key,
            label: row.label,
            rowClass: 'cab-o-row',
            cells: this.cellsFor(row.years, row.cents, this.summaryMoney)
        }));
        const totalRow = {
            key: 'base-total',
            label: 'Total budget',
            rowClass: 'cab-o-row cab-o-row_total',
            cells: this.cellsFor(baseYears, baseCents, this.summaryMoney)
        };
        const grandRows = [
            {
                key: 'percentage',
                label: 'Additional amount (' + percent + '%)',
                rowClass: 'cab-o-row',
                cells: this.cellsFor(additionalYears, additionalCents, this.totalsMoney)
            },
            {
                key: 'grand-total',
                label: 'Grand total',
                rowClass: 'cab-o-row cab-o-row_total',
                cells: this.cellsFor(grandYears, grandCents, this.totalsMoney)
            }
        ];
        return {
            letter: this.policyTabList[this.policyTabList.length - 1].letter,
            headers: [...YEAR_LABELS.slice(0, this.yearCount), 'Total (INR)'].map((label) => ({ key: label, label })),
            summaryRows,
            totalRow,
            grandTitle: 'Grand Total (total budget +' + percent + '%)',
            grandIntro: 'The ' + percent + '% rate is configured on the Yearly Scheme and is applied once to the total budget.',
            grandRows,
            capWarning: overBudgetCap
                ? 'Warning: Grand Total exceeds the Budget Cap (INR ' + capRupees.toLocaleString('en-IN') + ').'
                : '',
            durationNote: 'Grant duration: ' + this.yearCount + ' years.',
            note:
                'Amounts in INR from saved budget subsections. Single-year costs are shown in the selected year. ' +
                'The additional ' + percent + '% is configured on the Yearly Scheme and is applied once after summing ' +
                'all budget sections. A dash means zero; "Not available" means data or a year allocation is missing.',
            capNote:
                'Total budget including the additional percentage must not exceed INR ' + this.policy.capCrore + ' crore.',
            capNoteClass: overPolicyCap ? 'cab-note cab-over' : 'cab-note'
        };
    }
}