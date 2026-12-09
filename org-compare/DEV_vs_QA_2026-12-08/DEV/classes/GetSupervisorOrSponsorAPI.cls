/**
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 * Class Name      : GetSupervisorOrSponsorAPI
 * Author          : <YourName>
 * Created Date    : Sep 26, 2026
 * Last Modified By: <YourName>
 * Last Modified On: Sep 26, 2026
 * Description     : This class implements for......
 *  
 * Change History  :
 *  Date          │   Author     │   Change
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 *  Sep 26, 2026  │ <YourName>   │ Initial version
 * ――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――――
 */
@RestResource(urlMapping='/GetSupervisorOrSponsors/*')
global without sharing class GetSupervisorOrSponsorAPI {

    @HttpGet
    global static GetParticipantResponseWrapper getParticipants() {
        GetParticipantResponseWrapper response = new GetParticipantResponseWrapper();

        try {
            RestRequest req = RestContext.request;
            String proposalId = req.params.get('proposalId');
            String participantId = req.params.get('contactId');

            if (String.isBlank(proposalId)) {
                response.success = false;
                response.message = 'proposalId is required.';
                return response;
            }
            if (String.isBlank(participantId)) {
                response.success = false;
                response.message = 'participantId is required.';
                return response;
            }

            List<Proposal__c> proposalList = [
                SELECT Id FROM Proposal__c WHERE Id = :proposalId LIMIT 1
            ];
            if (proposalList.isEmpty()) {
                response.success = false;
                response.message = 'No Proposal found for the given proposalId.';
                return response;
            }
            Id resolvedProposalId = proposalList[0].Id;
            response.proposalId = resolvedProposalId;

            List<ParticipantWrapper> participantDetails = new List<ParticipantWrapper>();

            List<Proposal_Participant_Association__c> ppaList = [
                SELECT Id, Name, OwnerId, CreatedById, LastModifiedById, CurrencyIsoCode,
                       Proposal__c, Participant__c,
                       Roles__c, Stage__c, Status__c,
                       Relationship_of_current_app_to_Host__c,
                       How_will_you_support_Applicant_s_career__c,
                       Share_your_plan_how_you_will_manage__c,
                       Your_present_past_relevant_grants__c,
                       how_application_align__c,
                       Number_of_postdocs_trained_in_your_lab__c,
                       Added_for_Additional_Role__c, Added_for_Full__c,
                       Notify_through_Email__c, Email_Sent__c,
                       Re_Notify_Count__c, First_Email_Sent_Date_and_Time__c,
                       Invitation_Link__c,
                       Document_Status__c, Document_Status_for_Full__c,
                       Document_Uploaded__c, Document_Uploaded_for_Full__c,
                       Document_URL__c, Document_URL_for_Full__c,
                       Participant__r.Id,
                       Participant__r.Name,
                       Participant__r.Salutation,
                       Participant__r.FirstName,
                       Participant__r.MiddleName,
                       Participant__r.LastName,
                       Participant__r.Suffix,
                       Participant__r.AccountId,
                       Participant__r.Account.Name,
                       Participant__r.Email,
                       Participant__r.Birthdate,
                       Participant__r.Department,
                       Participant__r.Gender__c,
                       Participant__r.Nationality__c,
                       Participant__r.Position__c,
                       Participant__r.Phone,
                       Participant__r.Title__c,
                       Participant__r.MailingStreet,
                       Participant__r.MailingCity,
                       Participant__r.MailingState,
                       Participant__r.MailingPostalCode,
                       Participant__r.MailingCountry,Participant__r.Research_Experience_After_Viva_Date_Mont__c,Participant__r.Research_Experience_After_Viva_Date_Yrs__c
                FROM Proposal_Participant_Association__c
                WHERE Proposal__c = :resolvedProposalId
                AND Participant__c != null AND Participant__c = : participantId
            ];

            for (Proposal_Participant_Association__c ppa : ppaList) {
                ParticipantWrapper pw = new ParticipantWrapper();

                // ---- PPA fields ----
                pw.ppaId = ppa.Id;
                pw.ppaName = ppa.Name;
                pw.ownerId = ppa.OwnerId;
                pw.createdById = ppa.CreatedById;
                pw.lastModifiedById = ppa.LastModifiedById;
                pw.currencyIsoCode = ppa.CurrencyIsoCode;
                pw.proposalId = ppa.Proposal__c;

                pw.role = ppa.Roles__c;
                pw.stage = ppa.Stage__c;
                pw.supervisorOrsponsorActiveStatus = ppa.Status__c;
                pw.relationshipOfCurrentApplicant = ppa.Relationship_of_current_app_to_Host__c;
                pw.howWillYouSupportApplicantsCareer = ppa.How_will_you_support_Applicant_s_career__c;
                pw.shareYourPlanHowYouWillManage = ppa.Share_your_plan_how_you_will_manage__c;
                pw.yourPresentPastRelevantGrants = ppa.Your_present_past_relevant_grants__c;
                pw.howApplicationAlign = ppa.how_application_align__c;
                pw.numberOfPostdocsTrainedInYourLab = ppa.Number_of_postdocs_trained_in_your_lab__c;

                pw.addedForAdditionalRoleInPPA = ppa.Added_for_Additional_Role__c;
                pw.partcipantAddedForFull = ppa.Added_for_Full__c;
                pw.notifyThroughEmailForPPA = ppa.Notify_through_Email__c;
                pw.emailSent = ppa.Email_Sent__c;
                pw.reNotifyCountForPPA = ppa.Re_Notify_Count__c;
                pw.firstEmailSentDateTimeForPPA = ppa.First_Email_Sent_Date_and_Time__c != null
                    ? ppa.First_Email_Sent_Date_and_Time__c.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss.SSS\'Z\'')
                    : null;
                pw.invitationLink = ppa.Invitation_Link__c;

                pw.documentStatus = ppa.Document_Status__c;
                pw.documentStatusForFull = ppa.Document_Status_for_Full__c;
                pw.documentUploadStatus = ppa.Document_Uploaded__c;
                pw.documentUploadedForFull = ppa.Document_Uploaded_for_Full__c;
                pw.documentUrl = ppa.Document_URL__c;
                pw.documentUrlForFull = ppa.Document_URL_for_Full__c;

                // ---- Contact fields (via Participant__r) ----
                if (ppa.Participant__r != null) {
                    pw.contactId = ppa.Participant__r.Id;
                    pw.name = ppa.Participant__r.Name;
                    pw.salutation = ppa.Participant__r.Salutation;
                    pw.firstName = ppa.Participant__r.FirstName;
                    pw.middleName = ppa.Participant__r.MiddleName;
                    pw.lastName = ppa.Participant__r.LastName;
                    pw.suffix = ppa.Participant__r.Suffix;
                    pw.email = ppa.Participant__r.Email;
                    pw.birthdate = ppa.Participant__r.Birthdate;
                    pw.department = ppa.Participant__r.Department;
                    pw.gender = ppa.Participant__r.Gender__c;
                    pw.nationality = ppa.Participant__r.Nationality__c;
                    pw.currentPosition = ppa.Participant__r.Position__c;
                    pw.telePhone = ppa.Participant__r.Phone;
                    pw.title = ppa.Participant__r.Title__c;
                    pw.mailingStreet = ppa.Participant__r.MailingStreet;
                    pw.mailingCity = ppa.Participant__r.MailingCity;
                    pw.mailingState = ppa.Participant__r.MailingState;
                    pw.mailingPostalCode = ppa.Participant__r.MailingPostalCode;
                    pw.mailingCountry = ppa.Participant__r.MailingCountry;
                    pw.experienceinYears = ppa.Participant__r.Research_Experience_After_Viva_Date_Yrs__c;
                    pw.experienceinMonths = ppa.Participant__r.Research_Experience_After_Viva_Date_Mont__c;
                    // ---- Account fields ----
                    pw.accountId = ppa.Participant__r.AccountId;
                    pw.organisation = ppa.Participant__r.Account != null
                        ? ppa.Participant__r.Account.Name
                        : null;
                }

                participantDetails.add(pw);
            }

            response.participants = participantDetails;
            response.success = true;
            response.message = 'Participant details retrieved successfully.';

        } catch (Exception ex) {
            response.success = false;
            response.message = 'Error retrieving participants: ' + ex.getMessage();
        }

        return response;
    }

    global class GetParticipantResponseWrapper {
        global Boolean success;
        global String message;
        global Id proposalId;
        global List<ParticipantWrapper> participants;
    }

    global class ParticipantWrapper {
        // ---- PPA: system / identity ----
        global Id ppaId;
        global String ppaName;
        global Id proposalId;
        global Id ownerId;
        global Id createdById;
        global Id lastModifiedById;
        global String currencyIsoCode;

        // ---- Contact ----
        global Id contactId;
        global String name;
        global String salutation;
        global String firstName;
        global String middleName;
        global String lastName;
        global String suffix;
        global String email;
        global Date birthdate;
        global String department;
        global String gender;
        global String nationality;
        global String currentPosition;
        global String telePhone;
        global String title;
        global String mailingStreet;
        global String mailingCity;
        global String mailingState;
        global String mailingPostalCode;
        global String mailingCountry;
        global Decimal experienceinMonths;
        global Decimal experienceinYears;

        // ---- Account ----
        global Id accountId;
        global String organisation;

        // ---- PPA: business fields ----
        global String role;
        global String stage;
        global String supervisorOrsponsorActiveStatus; // PPA.Status__c
        global String relationshipOfCurrentApplicant;
        global String howWillYouSupportApplicantsCareer;
        global String shareYourPlanHowYouWillManage;
        global String yourPresentPastRelevantGrants;
        global String howApplicationAlign;
        global Decimal numberOfPostdocsTrainedInYourLab;

        // ---- PPA: flags / notification ----
        global Boolean addedForAdditionalRoleInPPA;
        global Boolean partcipantAddedForFull;
        global Boolean notifyThroughEmailForPPA;
        global Boolean emailSent;
        global Decimal reNotifyCountForPPA;
        global String firstEmailSentDateTimeForPPA;
        global String invitationLink;

        // ---- PPA: documents ----
        global String documentStatus;
        global String documentStatusForFull;
        global Boolean documentUploadStatus;
        global Boolean documentUploadedForFull;
        global String documentUrl;
        global String documentUrlForFull;
    }
}