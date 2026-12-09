// Small helpers shared by the Collaborative Application Form components.

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

// Salesforce Date values arrive as 'YYYY-MM-DD'; parse by hand so the browser
// time zone can never shift the day.
export function formatDate(value) {
    if (!value) {
        return '';
    }
    const match = /^(\d{4})-(\d{2})-(\d{2})/.exec(value);
    if (!match) {
        return value;
    }
    return Number(match[3]) + ' ' + MONTHS[Number(match[2]) - 1] + ' ' + match[1];
}

export function initials(name) {
    const letters = (name || '')
        .trim()
        .split(/\s+/)
        .map((word) => word[0])
        .slice(0, 2)
        .join('')
        .toUpperCase();
    return letters || 'PI';
}

export function roleLabel(member) {
    if (member?.role === 'lead') {
        return 'Team Lead PI';
    }
    return member?.role === 'pi' ? 'Team PI' : 'PI role not assigned';
}

// Some Salesforce text fields hold plain multi-line text, others hold HTML. Show
// both through lightning-formatted-rich-text, keeping the line breaks of plain text.
export function toRichText(value) {
    if (!value) {
        return '';
    }
    if (/<\/?[a-z][^>]*>/i.test(value)) {
        return value;
    }
    return String(value)
        .replace(/&/g, '&amp;')
        .replace(/</g, '&lt;')
        .replace(/>/g, '&gt;')
        .replace(/\r?\n/g, '<br>');
}

export function normalizeInstitution(value) {
    return (value || '').trim().replace(/\s+/g, ' ').toLowerCase();
}