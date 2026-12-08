import { LightningElement, api } from 'lwc';
import getHumanParticipants from '@salesforce/apex/CollaborativeApplicationFormController.getHumanParticipants';
import { toRichText } from 'c/cafUtils';

const HOSPITAL_OPTIONS = [
    { key: 'useFacility', label: 'I propose to use facilities within a hospital/clinic.', needsDetails: true },
    {
        key: 'patientsCaredFor',
        label: 'My research involves patients being cared for by a hospital/clinical facility.',
        needsDetails: true
    },
    { key: 'notRequired', label: 'My research does not require hospital/clinic facility.', needsDetails: false }
];

/*
 * 7. Human Participants - read-only staff view of HumanParticipants.jsx (MCG).
 * Labels, word limits and the block layout mirror the applicant portal.
 */
export default class CollaborativeApplicationFormHuman extends LightningElement {
    @api heading = '7. Human Participants';
    _recordId;
    data;
    isLoading = false;
    error;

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
            this.data = await getHumanParticipants({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load Human Participants.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    /* ---------------- question 1 ---------------- */

    get yesClass() {
        return 'cah-seg cah-seg_yes' + (this.data?.hasHumanElement ? ' cah-seg_on' : '');
    }

    get noClass() {
        return 'cah-seg' + (this.data?.hasHumanElement ? '' : ' cah-seg_on');
    }

    get yesSelected() {
        return this.data?.hasHumanElement === true;
    }

    get noSelected() {
        return this.data?.hasHumanElement === false;
    }

    get showDetails() {
        return this.data?.hasHumanElement === true && this.data?.hasDetails === true;
    }

    get showNoDetailsNote() {
        return this.data?.hasHumanElement === true && this.data?.hasDetails !== true;
    }

    /* ---------------- "My project involves" ---------------- */

    get involvesOptions() {
        const d = this.data || {};
        return [
            { key: 'human', label: 'Human participants', checked: d.involvesHumanParticipants },
            { key: 'stem', label: 'Experiments with human stem cells', checked: d.involvesStemCells },
            { key: 'personal', label: 'Personal data', checked: d.involvesPersonalData },
            { key: 'bio', label: 'Biological samples', checked: d.involvesBiologicalSamples }
        ].map((option) => ({
            ...option,
            itemClass: 'cah-check' + (option.checked ? ' cah-check_on' : ''),
            boxClass: 'cah-checkbox' + (option.checked ? ' cah-checkbox_on' : '')
        }));
    }

    text(label, value, words) {
        return {
            key: label,
            isText: true,
            isAge: false,
            label,
            wordsLabel: words ? ' (' + words + ' Words)' : '',
            value: toRichText(value)
        };
    }

    get blocks() {
        const d = this.data;
        if (!d) {
            return [];
        }
        const blocks = [];
        if (d.involvesHumanParticipants) {
            blocks.push({
                key: 'human',
                title: 'Human participants',
                fields: [
                    this.text('Sample size calculation, including statistical analysis', d.sampleSize),
                    this.text('Study population characteristics', d.populationChars),
                    this.text('Eligibility criteria', d.eligibility, 100),
                    {
                        key: 'age',
                        isText: false,
                        isAge: true,
                        label: 'Age',
                        ageMin: d.ageMin === null || d.ageMin === undefined ? '' : String(d.ageMin),
                        ageMax: d.ageMax === null || d.ageMax === undefined ? '' : String(d.ageMax)
                    },
                    this.text('Recruitment and retention plan', d.recruitment),
                    this.text('Timeline', d.timeline),
                    this.text(
                        'List the regulatory bodies responsible for ethical review of the project and indicate the expected timeline. Any additional regulatory approval obtained or anticipated may be listed',
                        d.humanRegulatory,
                        200
                    )
                ]
            });
        }
        if (d.involvesStemCells) {
            blocks.push({
                key: 'stem',
                title: 'Experiments with human stem cells',
                fields: [
                    this.text('Provide details of source of stem cells and nature of experiments.', d.stemCellSource, 200),
                    this.text(
                        'Identify the regulatory bodies responsible for ethical review, indicate the expected timeline, and confirm whether the host institution has the requisite regulatory committees in place. List any additional regulatory approvals obtained or anticipated',
                        d.stemCellRegulatory,
                        200
                    ),
                    this.text(
                        'What biohazards are associated with the experiments and what safety precautions are required?',
                        d.stemCellBiohazards,
                        100
                    ),
                    this.text('What is the protocol for waste management?', d.stemCellWaste, 100)
                ]
            });
        }
        if (d.involvesPersonalData) {
            blocks.push({
                key: 'personal',
                title: 'Personal data',
                fields: [
                    this.text(
                        'Provide details of sources of personal data, methods of data collection and nature of experiments',
                        d.personalDataSource
                    ),
                    this.text(
                        'List the regulatory bodies responsible for ethical review of the project and indicate the expected timeline. Any additional regulatory approval obtained or anticipated may be listed.',
                        d.personalDataRegulatory
                    ),
                    this.text(
                        'Describe the measures taken to protect the privacy, rights, and confidentiality of the human participants.',
                        d.personalDataPrivacy
                    )
                ]
            });
        }
        if (d.involvesBiologicalSamples) {
            blocks.push({
                key: 'bio',
                title: 'Biological samples',
                fields: [
                    this.text(
                        'Provide details of source of biological samples and nature of experiments',
                        d.biologicalSamplesSource
                    ),
                    this.text(
                        'List the regulatory bodies responsible for ethical review of the project and indicate the expected timeline. Any additional regulatory approval obtained or anticipated may be listed',
                        d.biologicalSamplesRegulatory,
                        200
                    ),
                    this.text(
                        'What biohazards are associated with the experiments and what safety precautions are required?',
                        d.biologicalSamplesBiohazards
                    )
                ]
            });
        }
        return blocks;
    }

    /* ---------------- question 2: hospital / clinical facility ---------------- */

    get hospitalOptions() {
        const saved = this.data?.hospitalOption;
        return HOSPITAL_OPTIONS.map((option) => {
            const selected = option.label === saved;
            return {
                key: option.key,
                label: option.label,
                itemClass: 'cah-radio' + (selected ? ' cah-radio_on' : ''),
                dotClass: 'cah-dot' + (selected ? ' cah-dot_on' : '')
            };
        });
    }

    get hospitalNeedsDetails() {
        return HOSPITAL_OPTIONS.some((option) => option.needsDetails && option.label === this.data?.hospitalOption);
    }

    get hospitalDetails() {
        return toRichText(this.data?.hospitalDetails);
    }

    get collaboratorLetter() {
        return this.data?.collaboratorLetter;
    }

    /* ---------------- question 3: informed consent ---------------- */

    get consentYesClass() {
        return 'cah-radio cah-radio_half' + (this.data?.requiresConsent ? ' cah-radio_on' : '');
    }

    get consentNoClass() {
        return 'cah-radio cah-radio_half' + (this.data?.requiresConsent ? '' : ' cah-radio_on');
    }

    get consentYesDot() {
        return 'cah-dot' + (this.data?.requiresConsent ? ' cah-dot_on' : '');
    }

    get consentNoDot() {
        return 'cah-dot' + (this.data?.requiresConsent ? '' : ' cah-dot_on');
    }

    get requiresConsent() {
        return this.data?.requiresConsent === true;
    }

    get consentDocument() {
        return this.data?.consentDocument;
    }

    handleRetry() {
        this.load();
    }
}