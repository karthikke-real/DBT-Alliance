import { LightningElement, api } from 'lwc';
import getHostTransferDetails from '@salesforce/apex/ServiceRequestApprovalController.getHostTransferDetails';

// A document belongs to a question of the Host Institution Transfer form by its User Document Title (Title__c).
// "match" is compared lower-case with "contains"; a document that matches no group lands under "Other documents".
const DOC_SECTIONS = [
    {
        key: 'm',
        label: 'm. Letter of Sponsor from CHI agreeing to facilitate the transfer. For ECF and CPHE, letter of Fellowship Supervisor also needs to be uploaded.',
        groups: [
            { key: 'm1', heading: '', match: 'letter of sponsor from chi' },
            { key: 'm2', heading: 'Letter of Fellowship Supervisor', match: 'letter of fellowship supervisor' }
        ]
    },
    {
        key: 'n',
        label: 'n. Contract of employment at NHI with information on gross annual salary if the Fellow has a salaried position at NHI.',
        groups: [{ key: 'n1', heading: '', match: 'contract of employment' }]
    },
    { key: 'o', participants: true },
    {
        key: 'p',
        label: "p. Letter from Sponsor explaining how they will support applicant's research and career development. Confirmation on India Alliance template (download Word file for template)",
        groups: [{ key: 'p1', heading: '', match: 'sponsor support letter' }]
    },
    {
        key: 'q',
        label: 'q. Fellowship Supervisor letter informing the following',
        bullets: [
            'Will the tenure at NHI extend beyond the duration for the proposed Fellowship',
            'Source(s) of personal salary support',
            'Relationship of current application to other work in the group of Fellowship Supervisor',
            'Mentoring plan for the India Alliance Fellow'
        ],
        groups: [{ key: 'q1', heading: '', match: 'fellowship supervisor letter' }]
    },
    {
        key: 'r',
        label: 'r. Equipment list from CHI: List of equipment purchased on India Alliance Fellowship attested by Head of procurement/purchase department and also head of institution/Sponsor',
        groups: [{ key: 'r1', heading: '', match: 'equipment list' }]
    }
];

export default class ServiceRequestHostTransferView extends LightningElement {
    @api requestId;
    @api requestName;
    @api proposalId;
    @api requestType;
    @api newHostInstitution;
    @api city;
    @api state;
    @api country;
    @api proposedStartDate; // already formatted for display
    @api considerations;
    @api infrastructure;
    @api transitionPlan;
    @api sponsorName;
    @api supervisorName;

    isLoading = true;
    error;
    host;
    participants = [];
    documents = [];

    connectedCallback() {
        this.loadDetails();
    }

    async loadDetails() {
        this.isLoading = true;
        this.error = undefined;
        try {
            const result = await getHostTransferDetails({ serviceRequestId: this.requestId });
            this.host = result.host;
            this.participants = result.participants || [];
            this.documents = (result.documents || []).map((d) => ({ ...d, hasUrl: !!d.url }));
        } catch (e) {
            this.error = e?.body?.message || e?.message || 'Unable to load the request details.';
        } finally {
            this.isLoading = false;
        }
    }

    get title() {
        return this.requestName ? `View Details - ${this.requestName}` : 'View Details';
    }

    get proposalDisplay() {
        return this.proposalId || '—';
    }

    get typeDisplay() {
        return this.requestType || '—';
    }

    // ---- proposed new host (Host Account; the request's own values when the Account has none) ----
    get hostName() {
        return this.host?.name || this.newHostInstitution || '—';
    }

    get hostCity() {
        return this.host?.city || this.city || '—';
    }

    get hostDistrict() {
        return this.host?.district || '—';
    }

    get hostState() {
        return this.host?.state || this.state || '—';
    }

    get hostCountry() {
        return this.host?.country || this.country || '—';
    }

    get hostPincode() {
        return this.host?.pincode || '—';
    }

    get hostPhone() {
        return this.host?.phone || '—';
    }

    get hostEmail() {
        return this.host?.email || '—';
    }

    get hostNonProfit() {
        return this.host?.isNonProfit || '—';
    }

    get startDateDisplay() {
        return this.proposedStartDate || '—';
    }

    get bannerText() {
        const place = [this.host?.city || this.city, this.host?.district, this.host?.state || this.state, this.host?.country || this.country]
            .filter(Boolean)
            .join(', ');
        const start = this.proposedStartDate ? `, starting ${this.proposedStartDate}` : '';
        return `Transfer to ${this.hostName}${place ? ` (${place})` : ''}${start}.`;
    }

    // ---- the form's questions, in order ----
    get sections() {
        const unmatched = [...this.documents];
        const sections = DOC_SECTIONS.map((def) => {
            if (def.participants) {
                return { key: def.key, isParticipants: true, label: 'o. Name of Sponsor at NHI', participantRows: this.participantRows };
            }
            const groups = def.groups.map((g) => {
                const docs = [];
                for (let i = unmatched.length - 1; i >= 0; i--) {
                    if ((unmatched[i].title || '').toLowerCase().includes(g.match)) {
                        docs.unshift(unmatched.splice(i, 1)[0]);
                    }
                }
                return { key: g.key, heading: g.heading, docs, isEmpty: docs.length === 0 };
            });
            return {
                key: def.key,
                isDocs: true,
                label: def.label,
                bullets: (def.bullets || []).map((text, index) => ({ key: `${def.key}${index}`, text })),
                hasBullets: !!def.bullets,
                groups
            };
        });
        if (unmatched.length) {
            sections.push({
                key: 'other',
                isDocs: true,
                label: 'Other documents',
                bullets: [],
                hasBullets: false,
                groups: [{ key: 'other1', heading: '', docs: unmatched, isEmpty: false }]
            });
        }
        return sections;
    }

    get textQuestions() {
        return [
            {
                key: 'j',
                label: 'j. What considerations led you to choose this institution for your research? How does your India Alliance funded research relate to existing research at this institution? (Text response 250 words)',
                value: this.considerations
            },
            {
                key: 'k',
                label: 'k. What existing infrastructure at the Host Institution will be useful for your India Alliance funded research project? How do you plan to fulfil any special requirements if not available at the Host Institution?',
                value: this.infrastructure
            },
            {
                key: 'l',
                label: 'l. Transition plan of research activities and support staff hired on Fellowship',
                value: this.transitionPlan
            }
        ];
    }

    // Participants added at the request; when none were saved, the sponsor / supervisor names typed on the request
    get participantRows() {
        let rows = this.participants.map((p) => ({ key: p.id, role: p.role || '—', name: p.name || '—' }));
        if (!rows.length) {
            rows = [
                { key: 'sponsor', role: 'Sponsor', name: this.sponsorName },
                { key: 'supervisor', role: 'Supervisor', name: this.supervisorName }
            ].filter((r) => r.name);
        }
        return rows.map((r, index) => ({ ...r, label: `Participant ${index + 1}` }));
    }

    handleClose() {
        this.dispatchEvent(new CustomEvent('close'));
    }
}
