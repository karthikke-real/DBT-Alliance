// @RestResource(urlMapping='/collaborativeSponsor')
// global without sharing class CollaborativeSponsorAPI {
//     global class Request {
//         public String action; public Id proposalId; public Id actorContactId; public Id contactId;
//         public Id expectedSponsorId; public Long expectedModified;
//     }
//     global class Response { public Boolean success; public String message; }
//     private class SponsorException extends Exception {}
//     @HttpPost global static Response save() {
//         Savepoint checkpoint = Database.setSavepoint();
//         Response result = new Response();
//         try {
//             Request req = (Request)JSON.deserialize(RestContext.request.requestBody.toString(),Request.class);
//             if (req == null || req.proposalId == null || req.actorContactId == null || !new Set<String>{'save','invite'}.contains(req.action)) throw new SponsorException('Invalid sponsor request.');
//             Proposal__c proposal = [SELECT Id, Proposal_Status__c, RecordType.DeveloperName FROM Proposal__c WHERE Id = :req.proposalId FOR UPDATE];
//             if (!CollaborativeSponsorRules.SCHEMES.contains(proposal.RecordType.DeveloperName)) throw new SponsorException('Unsupported grant type.');
//             List<Applicant_Proposal_Association__c> actors = [SELECT Id, PI_Role__c, Contact__r.AccountId FROM Applicant_Proposal_Association__c WHERE Proposal__c = :req.proposalId AND Contact__c = :req.actorContactId AND Type__c = 'Applicant' AND PI_Role__c IN :CollaborativeRoles.INVESTIGATOR_ROLES];
//             if (actors.size() != 1 || actors[0].Contact__r.AccountId == null) throw new SponsorException('Your PI institution could not be verified.');
//             if (proposal.Proposal_Status__c != 'Draft') {
//                 Set<Id> leads = new Set<Id>();
//                 for (Applicant_Proposal_Association__c lead : [SELECT Id FROM Applicant_Proposal_Association__c WHERE Proposal__c = :req.proposalId AND Type__c = 'Applicant' AND PI_Role__c = 'Team Lead PI']) leads.add(lead.Id);
//                 Boolean reopened = false;
//                 for (Scheme_Section__c section : [SELECT Section_Name__c FROM Scheme_Section__c WHERE Applicant_Proposal_Association__c IN :leads AND Application_Stages__c = 'Full' AND Reopen_Status__c = 'Reopen']) {
//                     String name = section.Section_Name__c == null ? '' : section.Section_Name__c.replaceAll('[^a-zA-Z0-9]','').toLowerCase();
//                     if (name == 'otherroles' || name == 'additionalrole') reopened = true;
//                 }
//                 if (!reopened) throw new SponsorException('Sponsor changes require a Draft proposal or reopened Other Roles.');
//             }
//             Id institution = actors[0].Contact__r.AccountId;
//             // Only email requests may target another institution. The target must
//             // already be an assigned Sponsor on this proposal, at a current PI institution.
//             if (req.action == 'invite' && actors[0].PI_Role__c == 'Team Lead PI') {
//                 List<Proposal_Participant_Association__c> targets = [SELECT Id, Participant__c, Participant__r.AccountId FROM Proposal_Participant_Association__c WHERE Id = :req.expectedSponsorId AND Proposal__c = :req.proposalId AND Roles__c = 'Sponsor' AND Participant__c = :req.contactId];
//                 if (targets.size() != 1 || targets[0].Participant__r.AccountId == null) throw new SponsorException('Save the selected sponsor on this proposal before inviting.');
//                 institution = targets[0].Participant__r.AccountId;
//                 Integer piCount = [SELECT count() FROM Applicant_Proposal_Association__c WHERE Proposal__c = :req.proposalId AND Type__c = 'Applicant' AND PI_Role__c IN :CollaborativeRoles.INVESTIGATOR_ROLES AND Contact__r.AccountId = :institution];
//                 if (piCount == 0) throw new SponsorException('The sponsor institution must belong to the current Research Team.');
//             }
//             List<Proposal_Participant_Association__c> previous = [SELECT Id, Participant__c, Notify_through_Email__c, Re_Notify_Count__c, LastModifiedDate FROM Proposal_Participant_Association__c WHERE Proposal__c = :req.proposalId AND Roles__c = 'Sponsor' AND Participant__r.AccountId = :institution FOR UPDATE];
//             if (previous.size() > 1) throw new SponsorException('Resolve duplicate sponsors for your institution in Salesforce.');
//             Boolean unchangedAssignment = req.action == 'save' && previous.size() == 1 && previous[0].Participant__c == req.contactId;
//             if ((previous.isEmpty() && req.expectedSponsorId != null) || (!previous.isEmpty() && (previous[0].Id != req.expectedSponsorId || (!unchangedAssignment && (req.expectedModified == null || previous[0].LastModifiedDate.getTime() != req.expectedModified))))) throw new SponsorException('The sponsor changed. Refresh Other Roles before saving.');
//             if (req.contactId != null) {
//                 Contact contact = [SELECT Id, AccountId, Email FROM Contact WHERE Id = :req.contactId];
//                 if (contact.AccountId != institution || String.isBlank(contact.Email)) throw new SponsorException(req.action == 'invite' ? 'Select an assigned sponsor with an email address from this institution.' : 'Select a sponsor with an email address from your own institution.');
//             }
//             if (req.action == 'invite') {
//                 if (previous.isEmpty() || previous[0].Participant__c != req.contactId) throw new SponsorException('Save the selected institution sponsor before inviting.');
//                 Proposal_Participant_Association__c row = previous[0];
//                 if (row.Notify_through_Email__c && row.LastModifiedDate.getTime() > Datetime.now().getTime()-60000) throw new SponsorException('Wait one minute before requesting a reminder.');
//                 if (row.Notify_through_Email__c) row.Re_Notify_Count__c = (row.Re_Notify_Count__c == null ? 0 : row.Re_Notify_Count__c)+1;
//                 row.Notify_through_Email__c = true; row.Email_Sent__c = false;
//                 CollaborativeSponsorEndorsementRules.Context route=CollaborativeSponsorEndorsementRules.contexts(new Set<Id>{row.Id}).get(row.Id);
//                 if(route==null||!route.valid)throw new SponsorException('Verify the Sponsor institution and current Team Lead PI before inviting.');
//                 // Keep a previous direct-link token valid if the provider rejects a reminder.
//                 if(!route.direct)row.Invitation_Link__c = null;
//                 update row;
//             } else if (previous.isEmpty() || previous[0].Participant__c != req.contactId) {
//                 if (!previous.isEmpty()) delete previous;
//                 if (req.contactId != null) insert new Proposal_Participant_Association__c(Proposal__c=req.proposalId,Participant__c=req.contactId,Roles__c='Sponsor',Notify_through_Email__c=false,Document_Status_for_Full__c='Pending',Document_Uploaded_for_Full__c=false);
//             }
//             CollaborativeSponsorRules.refresh(new Set<Id>{req.proposalId});
//             result.success = true; result.message = 'Institution sponsor saved.';
//         } catch (Exception ex) {
//             Database.rollback(checkpoint); result.success = false; result.message = ex.getMessage();
//         }
//         return result;
//     }
// }



@RestResource(urlMapping='/collaborativeSponsor')
global without sharing class CollaborativeSponsorAPI {
    global class Request {
        public String action; public Id proposalId; public Id actorContactId; public Id contactId;
        public Id expectedSponsorId; public Long expectedModified;
    }
    global class Response { public Boolean success; public String message; }
    private class SponsorException extends Exception {}
    @HttpPost global static Response save() {
        Savepoint checkpoint = Database.setSavepoint();
        Response result = new Response();
        try {
            Request req = (Request)JSON.deserialize(RestContext.request.requestBody.toString(),Request.class);
            if (req == null || req.proposalId == null || req.actorContactId == null || !new Set<String>{'save','invite'}.contains(req.action)) throw new SponsorException('Invalid sponsor request.');
            Proposal__c proposal = [SELECT Id, Proposal_Status__c, RecordType.DeveloperName FROM Proposal__c WHERE Id = :req.proposalId FOR UPDATE];
            if (!CollaborativeSponsorRules.SCHEMES.contains(proposal.RecordType.DeveloperName)) throw new SponsorException('Unsupported grant type.');
            List<Applicant_Proposal_Association__c> actors = [SELECT Id, PI_Role__c, Contact__r.AccountId FROM Applicant_Proposal_Association__c WHERE Proposal__c = :req.proposalId AND Contact__c = :req.actorContactId AND Type__c = 'Applicant' AND PI_Role__c IN :CollaborativeRoles.INVESTIGATOR_ROLES];
            if (actors.size() != 1 || actors[0].Contact__r.AccountId == null) throw new SponsorException('Your PI institution could not be verified.');
            if (proposal.Proposal_Status__c != 'Draft') {
                Set<Id> leads = new Set<Id>();
                for (Applicant_Proposal_Association__c lead : [SELECT Id FROM Applicant_Proposal_Association__c WHERE Proposal__c = :req.proposalId AND Type__c = 'Applicant' AND PI_Role__c = 'Team Lead PI']) leads.add(lead.Id);
                Boolean reopened = false;
                for (Scheme_Section__c section : [SELECT Section_Name__c FROM Scheme_Section__c WHERE Applicant_Proposal_Association__c IN :leads AND Application_Stages__c = 'Full' AND Reopen_Status__c = 'Reopen']) {
                    String name = section.Section_Name__c == null ? '' : section.Section_Name__c.replaceAll('[^a-zA-Z0-9]','').toLowerCase();
                    if (name == 'otherroles' || name == 'additionalrole') reopened = true;
                }
                if (!reopened) throw new SponsorException('Sponsor changes require a Draft proposal or reopened Other Roles.');
            }
            Id institution = actors[0].Contact__r.AccountId;
            // Only email requests may target another institution. The target must
            // already be an assigned Sponsor on this proposal, at a current PI institution.
            if (req.action == 'invite' && actors[0].PI_Role__c == 'Team Lead PI') {
                List<Proposal_Participant_Association__c> targets = [SELECT Id, Participant__c, Participant__r.AccountId FROM Proposal_Participant_Association__c WHERE Id = :req.expectedSponsorId AND Proposal__c = :req.proposalId AND Roles__c = 'Sponsor' AND Participant__c = :req.contactId];
                if (targets.size() != 1 || targets[0].Participant__r.AccountId == null) throw new SponsorException('Save the selected sponsor on this proposal before inviting.');
                institution = targets[0].Participant__r.AccountId;
                Integer piCount = [SELECT count() FROM Applicant_Proposal_Association__c WHERE Proposal__c = :req.proposalId AND Type__c = 'Applicant' AND PI_Role__c IN :CollaborativeRoles.INVESTIGATOR_ROLES AND Contact__r.AccountId = :institution];
                if (piCount == 0) throw new SponsorException('The sponsor institution must belong to the current Research Team.');
            }
            List<Proposal_Participant_Association__c> previous = [SELECT Id, Participant__c, Notify_through_Email__c, Re_Notify_Count__c, LastModifiedDate FROM Proposal_Participant_Association__c WHERE Proposal__c = :req.proposalId AND Roles__c = 'Sponsor' AND Participant__r.AccountId = :institution FOR UPDATE];
            if (previous.size() > 1) throw new SponsorException('Resolve duplicate sponsors for your institution in Salesforce.');
            Boolean unchangedAssignment = req.action == 'save' && previous.size() == 1 && previous[0].Participant__c == req.contactId;
            if ((previous.isEmpty() && req.expectedSponsorId != null) || (!previous.isEmpty() && (previous[0].Id != req.expectedSponsorId || (!unchangedAssignment && (req.expectedModified == null || previous[0].LastModifiedDate.getTime() != req.expectedModified))))) throw new SponsorException('The sponsor changed. Refresh Other Roles before saving.');
            if (req.contactId != null) {
                Contact contact = [SELECT Id, AccountId, Email FROM Contact WHERE Id = :req.contactId];
                if (contact.AccountId != institution || String.isBlank(contact.Email)) throw new SponsorException(req.action == 'invite' ? 'Select an assigned sponsor with an email address from this institution.' : 'Select a sponsor with an email address from your own institution.');
            }
            if (req.action == 'invite') {
                if (previous.isEmpty() || previous[0].Participant__c != req.contactId) throw new SponsorException('Save the selected institution sponsor before inviting.');
                Proposal_Participant_Association__c row = previous[0];
                if (row.Notify_through_Email__c && row.LastModifiedDate.getTime() > Datetime.now().getTime()-60000) throw new SponsorException('Wait one minute before requesting a reminder.');
                if (row.Notify_through_Email__c) row.Re_Notify_Count__c = (row.Re_Notify_Count__c == null ? 0 : row.Re_Notify_Count__c)+1;
                row.Notify_through_Email__c = true; row.Email_Sent__c = false;
                CollaborativeSponsorEndorsementRules.Context route=CollaborativeSponsorEndorsementRules.contexts(new Set<Id>{row.Id}).get(row.Id);
                if(route==null||!route.valid)throw new SponsorException('Verify the Sponsor institution and current Team Lead PI before inviting.');
                // Keep a previous direct-link token valid if the provider rejects a reminder.
                if(!route.direct)row.Invitation_Link__c = null;
                update row;
            } else if (previous.isEmpty() || previous[0].Participant__c != req.contactId) {
                if (!previous.isEmpty()) delete previous;
                if (req.contactId != null) {
                    insert new Proposal_Participant_Association__c(Proposal__c=req.proposalId,Participant__c=req.contactId,Roles__c='Sponsor',Notify_through_Email__c=false,Document_Status_for_Full__c='Pending',Document_Uploaded_for_Full__c=false);
                    // Mark the saved sponsor's Contact.
                    update new Contact(Id=req.contactId,Added_as_Sponsor__c=true);
                }
            }
            CollaborativeSponsorRules.refresh(new Set<Id>{req.proposalId});
            result.success = true; result.message = 'Institution sponsor saved.';
        } catch (Exception ex) {
            Database.rollback(checkpoint); result.success = false; result.message = ex.getMessage();
        }
        return result;
    }
}