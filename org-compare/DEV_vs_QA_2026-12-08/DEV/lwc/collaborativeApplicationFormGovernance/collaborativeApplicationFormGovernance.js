import { LightningElement, api } from 'lwc';
import getGovernance from '@salesforce/apex/CollaborativeApplicationFormController.getGovernance';
import { toRichText } from 'c/cafUtils';

// Titles, help text and word limits mirror MCGGovernanceOversight.jsx.
const NARRATIVES = [
    {
        key: 'coordinatorNarrative',
        title: 'a. Programme Coordinator',
        help: '(A programme coordinator must be appointed within 6 months of grant activation in the Team Lead PI’s group.)\nResponsibilities:\nManaging grant operations; Liaising with India Alliance; Organising regular team meetings; Managing reporting requirements\nPlease indicate any other responsibilities for this role. Also, provide an execution plan to ensure efficient project management and coordination. (250 words)'
    },
    {
        key: 'racNarrative',
        title: 'b. External Research Advisory Committee (RAC)',
        help: '(PIs are advised to constitute an Advisory Board that can provide critical feedback about the progress of the proposed project each year. The composition of the Advisory Board is at the discretion of the Principal Investigators and may include experts affiliated with the Host Institutions participating in the scheme or belong to any other financially eligible/not-for-profit research organizations)\nProvide details of the proposed structure and composition of the RAC, which will convene annually.\nResponsibilities: Monitor progress; Evaluate milestones; Provide strategic input; Advise on course corrections\nAdditionally, describe plans for engagement with the committee. Provide tentative names and affiliations of the committee members.'
    },
    {
        key: 'inclusivityNarrative',
        title: 'c. Inclusivity and resource sharing plan',
        help: 'India Alliance encourages the inclusion of investigators in the early stage of their career, preferably from emerging academic/research institutions.\nPlease describe if the team composition reflects this consideration and outline the team’s resource sharing strategies (general plan and back-up plan for any post-award changes). (250 words)'
    }
];

const TITLES_NEEDING_DOT = ['Dr', 'Mr', 'Ms', 'Mrs', 'Prof'];

/*
 * 12. Governance and Oversight - read-only staff view of MCGGovernanceOversight.jsx.
 * Programme Coordinator and RAC members are Additional_Partcipant__c records.
 */
export default class CollaborativeApplicationFormGovernance extends LightningElement {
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
            this.data = await getGovernance({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load Governance and Oversight.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    get narratives() {
        return NARRATIVES.map((field) => ({
            key: field.key,
            title: field.title,
            help: field.help,
            value: this.data?.[field.key]
        }));
    }

    notificationStatus(contact) {
        if (!contact.notified) {
            return 'Not notified';
        }
        return contact.emailSent ? 'Email sent' : 'Notification requested; sending not confirmed';
    }

    toCard(contact, heading) {
        const title = TITLES_NEEDING_DOT.includes(contact.title) ? contact.title + '.' : contact.title;
        const fields = [
            ['Title', title],
            ['First Name', contact.firstName],
            ['Last Name', contact.lastName],
            ['Current Position', contact.currentPosition],
            ['Organisation', contact.organisation],
            ['Email Address', contact.email],
            ['Nationality', contact.nationality],
            ['Gender', contact.gender],
            ['Department', contact.department],
            ['City/Town', contact.cityTown],
            ['District', contact.district],
            ['State', contact.state],
            ['Pincode', contact.pincode],
            ['Telephone No.', contact.telephone],
            ['Expertise', toRichText(contact.expertise)],
            [
                'Years of experience as independent PI',
                contact.yearsExperience === null || contact.yearsExperience === undefined ? '' : String(contact.yearsExperience)
            ]
        ];
        const required = ['Title', 'First Name', 'Last Name', 'Current Position', 'Organisation', 'Email Address'];
        const sent = contact.notified && contact.emailSent;
        return {
            key: contact.recordId,
            heading,
            fields: fields.map(([label, value]) => ({
                key: label,
                label,
                value,
                required: required.includes(label),
                isRich: label === 'Expertise'
            })),
            statusText: this.notificationStatus(contact),
            statusClass: 'cag-status' + (sent ? ' cag-status_sent' : '')
        };
    }

    get coordinatorCards() {
        return (this.data?.coordinators || []).map((contact) => this.toCard(contact, 'Programme Coordinator'));
    }

    get racCards() {
        return (this.data?.racMembers || []).map((contact, index) =>
            this.toCard(contact, 'Research Advisory Committee ' + (index + 1))
        );
    }

    get noCoordinator() {
        return (this.data?.coordinators || []).length === 0;
    }

    get noRac() {
        return (this.data?.racMembers || []).length === 0;
    }

    handleRetry() {
        this.load();
    }
}