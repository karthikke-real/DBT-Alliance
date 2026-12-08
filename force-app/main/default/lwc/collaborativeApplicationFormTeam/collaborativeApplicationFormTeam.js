import { LightningElement, api } from 'lwc';
import getInvestigatorProfiles from '@salesforce/apex/CollaborativeApplicationFormController.getInvestigatorProfiles';
import { initials, roleLabel, normalizeInstitution } from 'c/cafUtils';

// Mirrors researchTeamRules in the applicant portal (researchTeamLocal.js).
const RULES_BY_SCHEME = {
    mcg: { min: 3, max: 5, minInstitutions: 3, maxPerInstitution: 2, leadInIndia: true },
    ccg: { min: 2, max: 3 },
    cdg: { min: 2, max: 3 }
};

/*
 * 3. Research Team - read-only staff view of MCGResearchTeam / ResearchTeam.jsx.
 * Add / invite / remove / save actions of the applicant portal are not shown.
 */
export default class CollaborativeApplicationFormTeam extends LightningElement {
    @api heading = '3. Research Team';
    @api scheme = 'mcg';
    _recordId;
    members = [];
    isLoading = false;
    error;
    selectedAssociationId;
    showDetails = false;
    showCv = false;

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
            this.members = await getInvestigatorProfiles({ proposalId: this._recordId });
        } catch (e) {
            this.members = [];
            this.error = e?.body?.message || e?.message || 'Unable to load the research team.';
        } finally {
            this.isLoading = false;
        }
    }

    /* ---------------- derived data ---------------- */

    get lead() {
        return this.members.find((member) => member.role === 'lead');
    }

    // institution key -> members, in team order
    get institutionGroups() {
        const groups = new Map();
        this.members.forEach((member) => {
            const key = normalizeInstitution(member.institution);
            if (key) {
                groups.set(key, [...(groups.get(key) || []), member]);
            }
        });
        return groups;
    }

    get rules() {
        return RULES_BY_SCHEME[String(this.scheme || 'mcg').toLowerCase()] || RULES_BY_SCHEME.mcg;
    }

    get memberCount() {
        return this.members.length;
    }

    get institutionCount() {
        return this.institutionGroups.size;
    }

    get countLabel() {
        return this.memberCount + ' / ' + this.rules.max + ' investigators added';
    }

    get progressStyle() {
        return 'width:' + Math.min(100, (this.memberCount / this.rules.max) * 100) + '%';
    }

    get checks() {
        const lead = this.lead;
        const groups = [...this.institutionGroups.values()];
        const leadInIndia = (lead?.country || '').trim().toLowerCase() === 'india';
        const definitions = [
            {
                key: 'size',
                ok: this.memberCount >= this.rules.min && this.memberCount <= this.rules.max,
                label: 'Team size: ' + this.rules.min + '-' + this.rules.max + ' investigators, including the lead PI (' + this.memberCount + ' added)'
            },
            {
                key: 'institutions',
                ok: this.institutionCount >= this.rules.minInstitutions,
                label: 'Minimum ' + this.rules.minInstitutions + ' institutions (' + this.institutionCount + ' currently)'
            },
            {
                key: 'lead',
                ok: leadInIndia,
                label: !lead
                    ? 'Lead PI not assigned'
                    : 'Lead PI based in India' + (lead.institution ? ' (' + lead.institution + ')' : '')
            },
            {
                key: 'perInstitution',
                ok: groups.every((group) => group.length <= this.rules.maxPerInstitution),
                label: 'Institution limit: max ' + this.rules.maxPerInstitution + ' per institution'
            }
        ];
        // CCG / CDG only limit the team size; institution and India rules are MCG-specific.
        const applicable = this.rules.minInstitutions ? definitions : definitions.filter((check) => check.key === 'size');
        return applicable.map((check) => ({
            ...check,
            cardClass: 'cat-check ' + (check.ok ? 'cat-check_ok' : 'cat-check_warn'),
            iconName: check.ok ? 'utility:success' : 'utility:info'
        }));
    }

    get hasNoLeadWarning() {
        return !this.lead;
    }

    get memberRows() {
        return this.members.map((member) => ({
            ...member,
            initials: initials(member.name),
            displayName: member.name || 'Name not provided',
            roleText: roleLabel(member),
            roleClass: member.role === 'lead' ? 'cat-role cat-role_lead' : 'cat-role',
            institutionText: member.institution || 'Not provided',
            declarationText: 'Declaration ' + member.declarationStatus,
            declarationClass:
                'cat-pill ' + (member.declarationStatus === 'Complete' ? 'cat-pill_ok' : 'cat-pill_pending')
        }));
    }

    get noMembers() {
        return this.members.length === 0;
    }

    get institutionCards() {
        const cards = [...this.institutionGroups.values()].map((group) => {
            const hasLead = group.some((member) => member.role === 'lead');
            return {
                key: normalizeInstitution(group[0].institution),
                name: group[0].institution,
                hasLead,
                typeLabel: hasLead ? 'Lead institution' : 'Collaborating institution',
                countLabel: group.length + (group.length === 1 ? ' investigator' : ' investigators'),
                cardClass: 'cat-inst' + (hasLead ? ' cat-inst_lead' : ''),
                headClass: 'cat-inst-head' + (hasLead ? ' cat-inst-head_lead' : ''),
                typeClass: 'cat-inst-type' + (hasLead ? ' cat-inst-type_lead' : ''),
                members: group.map((member) => ({
                    key: member.associationId,
                    name: member.name || 'Name not provided',
                    email: member.email,
                    initials: initials(member.name),
                    roleText: member.role === 'lead' ? 'Team Lead PI' : 'Team PI',
                    avatarClass: 'cat-avatar' + (member.role === 'lead' ? ' cat-avatar_lead' : '')
                }))
            };
        });
        // Lead institution first, as in the applicant portal.
        return cards.sort((a, b) => Number(b.hasLead) - Number(a.hasLead));
    }

    get hasInstitutions() {
        return this.institutionCards.length > 0;
    }

    /* ---------------- details / CV popups ---------------- */

    get selectedMember() {
        const member = this.members.find((item) => item.associationId === this.selectedAssociationId);
        return member
            ? {
                  ...member,
                  initials: initials(member.name),
                  displayName: member.name || 'Name not provided',
                  roleText: member.role === 'lead' ? 'Team Lead PI' : 'Team PI',
                  emailText: member.email || 'Not provided',
                  institutionText: member.institution || 'Not provided'
              }
            : undefined;
    }

    handleView(event) {
        this.selectedAssociationId = event.currentTarget.dataset.id;
        this.showDetails = true;
        this.showCv = false;
    }

    handleCloseDetails() {
        this.showDetails = false;
    }

    handleViewCv() {
        this.showDetails = false;
        this.showCv = true;
    }

    handleCloseCv() {
        this.showCv = false;
    }

    handleRetry() {
        this.load();
    }
}