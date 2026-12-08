import { LightningElement, api } from 'lwc';
import getAnimalExperiments from '@salesforce/apex/CollaborativeApplicationFormController.getAnimalExperiments';
import { toRichText } from 'c/cafUtils';

// Labels, word limits and question order mirror AnimalExperiments.jsx (MCG).
const FIELD_CONFIG = {
    CCSEA_registration_number__c: {
        label: 'Provide the CCSEA registration number for the institution where the animal work will be conducted.',
        words: 200
    },
    Proposed_source_of_the_animals__c: { label: 'Proposed source of the animals.', words: 200 },
    severity_of_the_procedures_on_the_animal__c: {
        label: 'What would be the severity of the procedures on the animals?',
        words: 200,
        plain: true
    },
    Any_procedures_of_substantial_Severity__c: {
        label: 'Provide details of any procedures of substantial or moderate severity.',
        words: 250
    },
    Why_is_animal_use_necessary__c: {
        label: 'Why is animal use necessary: are there any other possible approaches?',
        words: 250
    },
    Why_is_are_the_species_most_appropriate__c: { label: 'Why is/are the species the most appropriate?', words: 200 },
    Sample_size_justification_and_Power__c: {
        label: 'Sample size justification and Power calculations with exclusion and inclusion criteria including Inclusion and exclusion criteria',
        words: 200
    },
    biohazards_associated__c: {
        label: 'What biohazards are associated with animal experimentation and what safety precautions are required?',
        words: 250
    },
    Protocol_for_waste_management__c: { label: 'What is the protocol for waste management?', words: 250 },
    Describe_procedure_to_be_implemented__c: {
        label: 'Describe procedures to be implemented to minimize stress and pain to the animal.',
        words: 250
    },
    Exprmnt_on_animals_terminal__c: {
        label: 'Are the experiments on the animals terminal or will the animal be monitored post procedure?',
        words: 250
    },
    Provide_details_of_source_of_stem_cellst__c: {
        label: 'Provide details of source of stem cells and nature of experiments.',
        words: 200
    },
    Reviewed_by_IAEC_with_timelines__c: {
        label: 'Specify if the project has been reviewed/will be reviewed by IAEC, with timelines.',
        words: 250
    },
    if_not_reviewed_by_IAEC_With_Timelines__c: {
        label: 'If not, list the regulatory bodies responsible for ethical review of the project and indicate the expected timeline. Any additional regulatory approval obtained or anticipated may be listed.',
        words: 200
    }
};

const QUESTION_ORDER = [
    'CCSEA_registration_number__c',
    'Proposed_source_of_the_animals__c',
    'severity_of_the_procedures_on_the_animal__c',
    'Any_procedures_of_substantial_Severity__c',
    'Why_is_animal_use_necessary__c',
    '__SPECIES__',
    'Why_is_are_the_species_most_appropriate__c',
    '__GRID__',
    'Sample_size_justification_and_Power__c',
    'biohazards_associated__c',
    'Protocol_for_waste_management__c',
    'Describe_procedure_to_be_implemented__c',
    'Exprmnt_on_animals_terminal__c',
    'Provide_details_of_source_of_stem_cellst__c',
    'Reviewed_by_IAEC_with_timelines__c',
    'if_not_reviewed_by_IAEC_With_Timelines__c'
];

// Questions 2-7 only appear once at least one "My proposal involves" option is ticked.
const FIRST_GROUP = [
    'CCSEA_registration_number__c',
    'Proposed_source_of_the_animals__c',
    'severity_of_the_procedures_on_the_animal__c',
    'Any_procedures_of_substantial_Severity__c',
    'Why_is_animal_use_necessary__c'
];

const SPECIES_OPTIONS = ['Rodents', 'Primate', 'Equidae', 'Genetically Altered', 'Other Animals'];
const STEM_CELLS_FIELD = 'Provide_details_of_source_of_stem_cellst__c';
const RADIO_LABEL =
    'Does your proposal include procedures to be carried out on animals which require formal approval?';

/*
 * 8. Animal Experiments - read-only staff view.
 */
export default class CollaborativeApplicationFormAnimals extends LightningElement {
    @api heading = '8. Animal Experiments';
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
            this.data = await getAnimalExperiments({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load Animal Experiments.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    get yesClass() {
        return 'caa-seg caa-seg_yes' + (this.data?.workToggle === 'Yes' ? ' caa-seg_on' : '');
    }

    get noClass() {
        return 'caa-seg' + (this.data?.workToggle === 'No' ? ' caa-seg_on' : '');
    }

    get yesSelected() {
        return this.data?.workToggle === 'Yes';
    }

    get noSelected() {
        return this.data?.workToggle === 'No';
    }

    get isUnanswered() {
        return !this.data?.workToggle;
    }

    get showQuestions() {
        return this.data?.workToggle === 'Yes';
    }

    get involvesOptions() {
        const d = this.data || {};
        return [
            { key: 'animals', label: 'The use of animals', checked: d.involvesAnimals },
            { key: 'tissue', label: 'The use of animal tissue', checked: d.involvesAnimalTissue },
            { key: 'stem', label: 'The use of non-human stem cells', checked: d.involvesStemCells }
        ].map((option) => ({
            ...option,
            itemClass: 'caa-check' + (option.checked ? ' caa-check_on' : ''),
            boxClass: 'caa-checkbox' + (option.checked ? ' caa-checkbox_on' : '')
        }));
    }

    get questions() {
        const d = this.data;
        if (!d) {
            return [];
        }
        const involvesAny = d.involvesAnimals || d.involvesAnimalTissue || d.involvesStemCells;
        const ordered = QUESTION_ORDER.filter((key) => key !== STEM_CELLS_FIELD || d.involvesStemCells);
        const first = ordered.filter((key) => FIRST_GROUP.includes(key));
        const second = ordered.filter((key) => !FIRST_GROUP.includes(key));
        const keys = involvesAny ? ['__RADIO__', ...first, ...second] : second;

        return keys.map((key, index) => this.buildQuestion(key, index + 2));
    }

    buildQuestion(key, number) {
        const base = {
            key,
            isRadio: false,
            isSpecies: false,
            isGrid: false,
            isPlain: false,
            isRich: false
        };
        const d = this.data;
        if (key === '__RADIO__') {
            return {
                ...base,
                isRadio: true,
                heading: number + '. ' + RADIO_LABEL,
                yesClass: 'caa-radio caa-radio_half' + (d.formalApproval === 'Yes' ? ' caa-radio_on' : ''),
                noClass: 'caa-radio caa-radio_half' + (d.formalApproval === 'No' ? ' caa-radio_on' : ''),
                yesDot: 'caa-dot' + (d.formalApproval === 'Yes' ? ' caa-dot_on' : ''),
                noDot: 'caa-dot' + (d.formalApproval === 'No' ? ' caa-dot_on' : '')
            };
        }
        if (key === '__SPECIES__') {
            const selected = (d.species || []).map((value) => value.toLowerCase());
            const otherSelected = selected.includes('other animals');
            return {
                ...base,
                isSpecies: true,
                heading: number + '. Which of the following species are used?',
                options: SPECIES_OPTIONS.map((label) => {
                    const checked = selected.includes(label.toLowerCase());
                    return {
                        key: label,
                        label,
                        itemClass: 'caa-check' + (checked ? ' caa-check_on' : ''),
                        boxClass: 'caa-checkbox' + (checked ? ' caa-checkbox_on' : ''),
                        checked
                    };
                }),
                otherSelected,
                otherAnimalNames: d.otherAnimalNames
            };
        }
        if (key === '__GRID__') {
            const rows = (d.rows || []).map((row, index) => ({
                key: row.recordId,
                number: index + 1,
                species: row.species,
                strain: row.strain,
                group: row.animalGroup,
                title: row.title,
                count: row.count === null || row.count === undefined ? '' : String(row.count)
            }));
            return {
                ...base,
                isGrid: true,
                heading: number + '. Details of animal numbers:',
                limitLabel: ' (Maximum 25 entries allowed)',
                rows,
                noRows: rows.length === 0
            };
        }
        const config = FIELD_CONFIG[key];
        return {
            ...base,
            isPlain: config.plain === true,
            isRich: config.plain !== true,
            heading: number + '. ' + config.label,
            limitLabel: ' (' + config.words + ' Words)',
            value: config.plain === true ? d.answers?.[key] : toRichText(d.answers?.[key])
        };
    }

    handleRetry() {
        this.load();
    }
}