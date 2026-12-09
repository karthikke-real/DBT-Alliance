export const emptyQuestion = () => ({
    Question_Text__c: '', Data_Type__c: '', Display_Order__c: '', Applies_To_Role__c: 'All PIs',
    Minimum_Value__c: '', Maximum_Value__c: '', Picklist_Values__c: '',
    Allowed_Values__c: '', Reference_Date__c: '', Offset_Months__c: 0,
    Eligibility_Error_Message__c: ''
});

const missing = value => value === '' || value === null || value === undefined;
const lines = value => String(value || '').split(/\r?\n/).map(v => v.trim()).filter(Boolean);

export function prepareQuestion(draft, yearlySchemeId) {
    const errors = [];
    const fields = { ...emptyQuestion(), ...draft, Yearly_Scheme__c: yearlySchemeId };
    fields.Question_Text__c = String(fields.Question_Text__c || '').trim();
    fields.Eligibility_Error_Message__c = String(fields.Eligibility_Error_Message__c || '').trim() || null;
    if ((fields.Eligibility_Error_Message__c || '').length > 1000) errors.push('Eligibility error message must be 1000 characters or fewer.');
    if (!yearlySchemeId) errors.push('Open this component on a Yearly Scheme record.');
    if (!['All PIs', 'Team Lead PI', 'Team PI'].includes(fields.Applies_To_Role__c)) errors.push('Select who this question applies to.');
    if (!fields.Question_Text__c) errors.push('Enter the question text.');
    if (!['Number', 'Date', 'Picklist', 'Boolean'].includes(fields.Data_Type__c)) errors.push('Select a supported data type.');
    if (missing(fields.Display_Order__c) || !Number.isInteger(Number(fields.Display_Order__c)) || Number(fields.Display_Order__c) < 1 || Number(fields.Display_Order__c) > 99999) {
        errors.push('Display order must be a whole number between 1 and 99999.');
    } else fields.Display_Order__c = Number(fields.Display_Order__c);

    if (fields.Data_Type__c === 'Number') {
        if (missing(fields.Minimum_Value__c) && missing(fields.Maximum_Value__c)) errors.push('Enter at least one number limit.');
        for (const name of ['Minimum_Value__c', 'Maximum_Value__c']) {
            fields[name] = missing(fields[name]) ? null : Number(fields[name]);
            if (fields[name] !== null && !Number.isFinite(fields[name])) errors.push('Number limits must be valid numbers.');
        }
        if (fields.Minimum_Value__c !== null && fields.Maximum_Value__c !== null && fields.Minimum_Value__c > fields.Maximum_Value__c) errors.push('Minimum value cannot exceed maximum value.');
    } else {
        fields.Minimum_Value__c = null;
        fields.Maximum_Value__c = null;
    }
    if (fields.Data_Type__c === 'Picklist' || fields.Data_Type__c === 'Boolean') {
        const choices = fields.Data_Type__c === 'Boolean' ? ['Yes', 'No'] : lines(fields.Picklist_Values__c);
        const allowed = lines(fields.Allowed_Values__c);
        if (!choices.length) errors.push('Enter the choices, one per line.');
        if (!allowed.length) errors.push('Enter at least one accepted answer.');
        if (new Set(choices).size !== choices.length || new Set(allowed).size !== allowed.length) errors.push('Remove duplicate choices or accepted answers.');
        if (allowed.some(value => !choices.includes(value))) errors.push('Every accepted answer must exactly match an available choice. For Boolean questions, use Yes or No.');
        fields.Picklist_Values__c = fields.Data_Type__c === 'Boolean' ? null : choices.join('\n');
        fields.Allowed_Values__c = allowed.join('\n');
    } else {
        fields.Picklist_Values__c = null;
        fields.Allowed_Values__c = null;
    }
    if (fields.Data_Type__c === 'Date') {
        const date = fields.Reference_Date__c;
        if (!/^\d{4}-\d{2}-\d{2}$/.test(date || '') || Number.isNaN(Date.parse(date)) || new Date(date).toISOString().slice(0, 10) !== date) errors.push('Enter a valid reference date.');
        const offset = missing(fields.Offset_Months__c) ? 0 : Number(fields.Offset_Months__c);
        if (!Number.isInteger(offset) || Math.abs(offset) > 99999) errors.push('Month offset must be a whole number between -99999 and 99999.');
        fields.Offset_Months__c = offset;
    } else {
        fields.Reference_Date__c = null;
        fields.Offset_Months__c = null;
    }
    for (const name of ['Question_Text__c', 'Picklist_Values__c', 'Allowed_Values__c']) {
        if ((fields[name] || '').length > 2000) errors.push('Question text, choices and accepted answers must each be 2000 characters or fewer.');
    }
    return { fields, errors };
}

export function ruleSummary(record) {
    switch (record.Data_Type__c) {
        case 'Number': return `Inclusive limits: ${missing(record.Minimum_Value__c) ? 'no minimum' : record.Minimum_Value__c} to ${missing(record.Maximum_Value__c) ? 'no maximum' : record.Maximum_Value__c}`;
        case 'Date': return `After ${record.Reference_Date__c || '(missing reference date)'} plus ${record.Offset_Months__c || 0} months`;
        case 'Picklist':
        case 'Boolean': return `Accepted: ${lines(record.Allowed_Values__c).join(', ') || '(not configured)'}`;
        default: return 'Unsupported data type';
    }
}

export function errorMessagePreview(draft) {
    if (!String(draft.Eligibility_Error_Message__c || '').trim()) return 'The standard eligibility message will be used.';
    const { fields, errors } = prepareQuestion(draft, 'preview');
    if (errors.length) return 'Complete the valid question settings to preview this message.';
    const date = value => value ? value.split('-').reverse().join('/') : '';
    let threshold = '';
    if (fields.Data_Type__c === 'Date') {
        const [year, month, day] = fields.Reference_Date__c.split('-').map(Number);
        const result = new Date(0);
        result.setUTCFullYear(year, month - 1 + fields.Offset_Months__c, 1);
        const last = new Date(result.getTime());
        last.setUTCMonth(last.getUTCMonth() + 1, 0);
        result.setUTCDate(Math.min(day, last.getUTCDate()));
        if (result.getUTCFullYear() < 1 || result.getUTCFullYear() > 9999) return 'The calculated date is outside the supported range.';
        threshold = result.toISOString().slice(0, 10);
    }
    const replacements = {
        minimum: fields.Minimum_Value__c ?? '', maximum: fields.Maximum_Value__c ?? '',
        date: date(threshold), referenceDate: date(fields.Reference_Date__c),
        offsetMonths: fields.Offset_Months__c ?? 0, allowedValues: lines(fields.Allowed_Values__c).join(', ')
    };
    return fields.Eligibility_Error_Message__c.replace(/\{\{(minimum|maximum|date|referenceDate|offsetMonths|allowedValues)\}\}/g, (_, key) => String(replacements[key]));
}