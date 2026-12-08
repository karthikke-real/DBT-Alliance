import { LightningElement, api } from 'lwc';
import getOtherRoles from '@salesforce/apex/CollaborativeApplicationFormController.getOtherRoles';

/*
 * 13. Other Roles - read-only staff view of MCGOtherRoles.jsx: a. Sponsors and
 * b. Team PI-Alternate. Invite / remind / add-contact actions are not shown.
 */
export default class CollaborativeApplicationFormOtherRoles extends LightningElement {
    @api heading = '13. Other Roles';
    // CCG shows Sponsors only; MCG also shows b. Team PI-Alternate.
    @api hideAlternates = false;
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
            this.data = await getOtherRoles({ proposalId: this._recordId });
        } catch (e) {
            this.data = undefined;
            this.error = e?.body?.message || e?.message || 'Unable to load Other Roles.';
        } finally {
            this.isLoading = false;
        }
    }

    get hasData() {
        return !!this.data;
    }

    // Same wording as sponsorEmailStatus() in the applicant portal.
    sponsorStatus(sponsor) {
        if (!sponsor.notifyRequested) {
            return 'Not invited';
        }
        if (sponsor.emailSent) {
            return 'Email sent';
        }
        return sponsor.invitationLink ? 'Sending not confirmed' : 'Email requested';
    }

    // Same wording as coordinatorNotificationStatus().
    notificationStatus(notified, emailSent) {
        if (!notified) {
            return 'Not notified';
        }
        return emailSent ? 'Email sent' : 'Notification requested; sending not confirmed';
    }

    get sponsors() {
        return (this.data?.sponsors || []).map((sponsor, index) => {
            const sent = sponsor.notifyRequested && sponsor.emailSent;
            return {
                key: sponsor.associationId,
                heading: 'Sponsor ' + (index + 1),
                institution: sponsor.institution,
                contact: (sponsor.name || '') + (sponsor.email ? ' — ' + sponsor.email : ''),
                statusText: this.sponsorStatus(sponsor),
                statusClass: 'cao-status' + (sent ? ' cao-status_sent' : ''),
                // View button: opens the sponsor's Document_URL_for_Full__c
                documentUrl: sponsor.documentUrl,
                hasDocument: !!sponsor.documentUrl
            };
        });
    }

    get showAlternates() {
        return !this.hideAlternates;
    }

    get noSponsors() {
        return (this.data?.sponsors || []).length === 0;
    }

    get alternates() {
        return (this.data?.alternates || []).map((card) => {
            const hasAlternate = Boolean(card.alternateRecordId);
            const sent = card.notified && card.emailSent;
            let roleLabel = 'PI role not assigned';
            if (card.piRole === 'lead') {
                roleLabel = 'Team Lead PI';
            } else if (card.piRole === 'pi') {
                roleLabel = 'Team PI';
            }
            return {
                key: card.associationId,
                roleLabel,
                piName: card.piName || card.piEmail,
                piEmail: card.piEmail,
                institution: card.institution || 'Institution not available',
                hasAlternate,
                contact: hasAlternate ? (card.alternateName || '') + (card.alternateEmail ? ' — ' + card.alternateEmail : '') : '',
                experienceChecked: card.hasThreeYearsExperience === true,
                boxClass: 'cao-checkbox' + (card.hasThreeYearsExperience === true ? ' cao-checkbox_on' : ''),
                statusText: hasAlternate ? this.notificationStatus(card.notified, card.emailSent) : 'No alternate assigned.',
                statusClass: 'cao-status' + (sent ? ' cao-status_sent' : '')
            };
        });
    }

    get noAlternates() {
        return (this.data?.alternates || []).length === 0;
    }

    handleRetry() {
        this.load();
    }
}