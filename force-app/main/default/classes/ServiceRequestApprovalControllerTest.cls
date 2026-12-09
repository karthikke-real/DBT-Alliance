@isTest
private class ServiceRequestApprovalControllerTest {

    @TestSetup
    static void setup() {
        insert new Service_Request__c(Status__c = 'Pending');
    }

    private static Service_Request__c fetch() {
        return [SELECT Id, Status__c, Rejection_Reason__c FROM Service_Request__c LIMIT 1];
    }

    @isTest
    static void getServiceRequests_returnsRows() {
        List<ServiceRequestApprovalController.RequestRow> rows = ServiceRequestApprovalController.getServiceRequests();
        System.assertEquals(1, rows.size());
        System.assertEquals('Pending', rows[0].status);
    }

    @isTest
    static void decide_accept() {
        Service_Request__c sr = fetch();
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        System.assertEquals('Accept', fetch().Status__c);
    }

    @isTest
    static void decide_rejectStoresReason() {
        Service_Request__c sr = fetch();
        ServiceRequestApprovalController.decide(sr.Id, 'Reject', ' Not eligible ', null);
        Service_Request__c after = fetch();
        System.assertEquals('Reject', after.Status__c);
        System.assertEquals('Not eligible', after.Rejection_Reason__c);
    }

    @isTest
    static void returnRequest_storesNeedClarification() {
        Service_Request__c sr = fetch();
        ServiceRequestApprovalController.returnRequest(sr.Id, ' Attach the medical certificate ', null);
        Service_Request__c after = [SELECT Status__c, Need_Clarification__c FROM Service_Request__c WHERE Id = :sr.Id];
        System.assertEquals('Return', after.Status__c);
        System.assertEquals('Attach the medical certificate', after.Need_Clarification__c);
    }

    @isTest
    static void returnRequest_withoutTextFails() {
        try {
            ServiceRequestApprovalController.returnRequest(fetch().Id, ' ', null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals('Pending', fetch().Status__c);
        }
    }

    @isTest
    static void returnedRequestCannotBeAcceptedButResubmittedCan() {
        Service_Request__c sr = fetch();
        ServiceRequestApprovalController.returnRequest(sr.Id, 'Need more detail', null);
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals('Return', fetch().Status__c);
        }
        update new Service_Request__c(Id = sr.Id, Status__c = 'Resubmitted', Clarification_Provided__c = 'Done');
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        System.assertEquals('Accept', fetch().Status__c);
    }

    @isTest
    static void decide_rejectWithoutReasonFails() {
        try {
            ServiceRequestApprovalController.decide(fetch().Id, 'Reject', ' ', null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals('Pending', fetch().Status__c);
        }
    }

    @isTest
    static void decide_invalidDecisionFails() {
        try {
            ServiceRequestApprovalController.decide(fetch().Id, 'Maybe', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals('Pending', fetch().Status__c);
        }
    }

    private static Service_Request__c dateChangeRequest(Date newStart, Date newEnd) {
        WOHI_Collaborator_Visit__c visit = new WOHI_Collaborator_Visit__c(
            Start_Date__c = Date.newInstance(2026, 10, 1),
            End_Date__c = Date.newInstance(2026, 10, 10),
            New_Start_Date__c = newStart,
            New_End_Date__c = newEnd,
            Service_Request_Status2__c = 'Change Request'
        );
        insert visit;
        Service_Request__c sr = new Service_Request__c(
            Status__c = 'Pending',
            Request_Type__c = 'Work Outside Host Institution (WOHI) - Date Change',
            WOHI_Collaborator_Visit__c = visit.Id
        );
        insert sr;
        return sr;
    }

    @isTest
    static void getServiceRequests_includesVisitDates() {
        Service_Request__c sr = dateChangeRequest(Date.newInstance(2026, 11, 1), Date.newInstance(2026, 11, 20));
        for (ServiceRequestApprovalController.RequestRow row : ServiceRequestApprovalController.getServiceRequests()) {
            if (row.id == sr.Id) {
                System.assertEquals(Date.newInstance(2026, 10, 1), row.startDate);
                System.assertEquals(Date.newInstance(2026, 10, 10), row.endDate);
                System.assertEquals(Date.newInstance(2026, 11, 1), row.newStartDate);
                System.assertEquals(Date.newInstance(2026, 11, 20), row.newEndDate);
                System.assertNotEquals(null, row.visitName);
                return;
            }
        }
        System.assert(false, 'Date Change request not returned');
    }

    @isTest
    static void decide_acceptDateChangeCopiesNewDatesToVisit() {
        Service_Request__c sr = dateChangeRequest(Date.newInstance(2026, 11, 1), Date.newInstance(2026, 11, 20));
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);

        System.assertEquals('Accept', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        WOHI_Collaborator_Visit__c visit = [
            SELECT Start_Date__c, End_Date__c, Service_Request_Status2__c, Service_Request_Status_Updated_Date__c
            FROM WOHI_Collaborator_Visit__c WHERE Id = :sr.WOHI_Collaborator_Visit__c
        ];
        System.assertEquals(Date.today(), visit.Service_Request_Status_Updated_Date__c);
        System.assertEquals(Date.newInstance(2026, 11, 1), visit.Start_Date__c);
        System.assertEquals(Date.newInstance(2026, 11, 20), visit.End_Date__c);
        System.assertEquals('Accepted', visit.Service_Request_Status2__c);

        // the Visit's pre-change dates are kept on the Service Request and shown as the Old dates
        Service_Request__c accepted = [SELECT Wohi_Old_Start_date__c, Wohi_Old_End_date__c FROM Service_Request__c WHERE Id = :sr.Id];
        System.assertEquals(Date.newInstance(2026, 10, 1), accepted.Wohi_Old_Start_date__c);
        System.assertEquals(Date.newInstance(2026, 10, 10), accepted.Wohi_Old_End_date__c);
        for (ServiceRequestApprovalController.RequestRow row : ServiceRequestApprovalController.getServiceRequests()) {
            if (row.id == sr.Id) {
                System.assertEquals(Date.newInstance(2026, 10, 1), row.startDate);
                System.assertEquals(Date.newInstance(2026, 10, 10), row.endDate);
                return;
            }
        }
        System.assert(false, 'Date Change request not returned');
    }

    @isTest
    static void decide_rejectDateChangeDoesNotStoreOldDates() {
        Service_Request__c sr = dateChangeRequest(Date.newInstance(2026, 11, 1), Date.newInstance(2026, 11, 20));
        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'No', null);
        Service_Request__c rejected = [SELECT Wohi_Old_Start_date__c, Wohi_Old_End_date__c FROM Service_Request__c WHERE Id = :sr.Id];
        System.assertEquals(null, rejected.Wohi_Old_Start_date__c);
        System.assertEquals(null, rejected.Wohi_Old_End_date__c);
    }

    private static Service_Request__c visitModificationRequest(String changeRequest) {
        WOHI_Collaborator_Visit__c visit = new WOHI_Collaborator_Visit__c(
            Start_Date__c = Date.newInstance(2026, 10, 1),
            End_Date__c = Date.newInstance(2026, 10, 10),
            Change_Request__c = changeRequest,
            Service_Request_Status2__c = 'Change Request',
            Service_Request_Status__c = 'Active'
        );
        insert visit;
        Service_Request__c sr = new Service_Request__c(
            Status__c = 'Pending',
            Request_Type__c = 'WOHI Visit Modification',
            WOHI_Collaborator_Visit__c = visit.Id
        );
        insert sr;
        return sr;
    }

    private static WOHI_Collaborator_Visit__c visitOf(Service_Request__c sr) {
        return [
            SELECT Service_Request_Status2__c, Service_Request_Status__c, Service_Request_Status_Updated_Date__c
            FROM WOHI_Collaborator_Visit__c WHERE Id = :sr.WOHI_Collaborator_Visit__c
        ];
    }

    @isTest
    static void decide_acceptVisitModificationAcceptsAndInactivatesDroppedVisit() {
        Service_Request__c sr = visitModificationRequest('Dropped');
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        WOHI_Collaborator_Visit__c visit = visitOf(sr);
        System.assertEquals('Accepted', visit.Service_Request_Status2__c);
        System.assertEquals('Inactive', visit.Service_Request_Status__c);
        System.assertEquals(Date.today(), visit.Service_Request_Status_Updated_Date__c);
    }

    @isTest
    static void decide_rejectVisitModificationRejectsAndKeepsVisitActive() {
        Service_Request__c sr = visitModificationRequest('Dropped');
        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'Not justified', null);
        WOHI_Collaborator_Visit__c visit = visitOf(sr);
        System.assertEquals('Rejected', visit.Service_Request_Status2__c);
        System.assertEquals('Active', visit.Service_Request_Status__c);
    }

    @isTest
    static void decide_acceptVisitModificationWithoutChangeRequestKeepsVisitActive() {
        Service_Request__c sr = visitModificationRequest(null);
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        WOHI_Collaborator_Visit__c visit = visitOf(sr);
        System.assertEquals('Accepted', visit.Service_Request_Status2__c);
        System.assertEquals('Active', visit.Service_Request_Status__c);
    }

    // a Replace request: the request points at the NEW visit (Inactive until accepted), which points back at the old one
    private static Service_Request__c visitReplaceRequest() {
        WOHI_Collaborator_Visit__c oldVisit = new WOHI_Collaborator_Visit__c(
            Start_Date__c = Date.newInstance(2026, 10, 1),
            End_Date__c = Date.newInstance(2026, 10, 10),
            Change_Request__c = 'Replaced',
            Service_Request_Status2__c = 'Change Request',
            Service_Request_Status__c = 'Active'
        );
        insert oldVisit;
        WOHI_Collaborator_Visit__c newVisit = new WOHI_Collaborator_Visit__c(
            Start_Date__c = Date.newInstance(2027, 1, 1),
            End_Date__c = Date.newInstance(2027, 2, 1),
            Change_Request__c = 'Replaced',
            Service_Request_Status2__c = 'Change Request',
            Service_Request_Status__c = 'Inactive',
            WOHI_Collaborator_Visit_Replaced_With__c = oldVisit.Id
        );
        insert newVisit;
        Service_Request__c sr = new Service_Request__c(
            Status__c = 'Under Approval',
            Request_Type__c = 'WOHI Visit Modification',
            WOHI_Collaborator_Visit__c = newVisit.Id
        );
        insert sr;
        return sr;
    }

    @isTest
    static void decide_acceptVisitReplaceActivatesNewVisitAndInactivatesOld() {
        Service_Request__c sr = visitReplaceRequest();
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        System.assertEquals('Accept', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        WOHI_Collaborator_Visit__c newVisit = visitOf(sr);
        System.assertEquals('Accepted', newVisit.Service_Request_Status2__c);
        System.assertEquals('Active', newVisit.Service_Request_Status__c);
        WOHI_Collaborator_Visit__c oldVisit = [
            SELECT Service_Request_Status2__c, Service_Request_Status__c
            FROM WOHI_Collaborator_Visit__c
            WHERE Id = :[SELECT WOHI_Collaborator_Visit_Replaced_With__c FROM WOHI_Collaborator_Visit__c WHERE Id = :sr.WOHI_Collaborator_Visit__c].WOHI_Collaborator_Visit_Replaced_With__c
        ];
        System.assertEquals('Inactive', oldVisit.Service_Request_Status__c);
        System.assertEquals('Accepted', oldVisit.Service_Request_Status2__c);
    }

    @isTest
    static void decide_rejectVisitReplaceKeepsOldActiveAndNewInactive() {
        Service_Request__c sr = visitReplaceRequest();
        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'Not justified', null);
        WOHI_Collaborator_Visit__c newVisit = visitOf(sr);
        System.assertEquals('Rejected', newVisit.Service_Request_Status2__c);
        System.assertEquals('Inactive', newVisit.Service_Request_Status__c);
        WOHI_Collaborator_Visit__c oldVisit = [
            SELECT Service_Request_Status2__c, Service_Request_Status__c
            FROM WOHI_Collaborator_Visit__c
            WHERE Id = :[SELECT WOHI_Collaborator_Visit_Replaced_With__c FROM WOHI_Collaborator_Visit__c WHERE Id = :sr.WOHI_Collaborator_Visit__c].WOHI_Collaborator_Visit_Replaced_With__c
        ];
        System.assertEquals('Active', oldVisit.Service_Request_Status__c);
        System.assertEquals('Rejected', oldVisit.Service_Request_Status2__c);
    }

    @isTest
    static void decide_acceptDateChangeWithoutNewDatesFails() {
        Service_Request__c sr = dateChangeRequest(null, null);
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals('Pending', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        }
    }

    @isTest
    static void decide_rejectDateChangeStampsDateOnly() {
        Service_Request__c sr = dateChangeRequest(Date.newInstance(2026, 11, 1), Date.newInstance(2026, 11, 20));
        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'Not justified', null);
        WOHI_Collaborator_Visit__c visit = [
            SELECT Start_Date__c, End_Date__c, Service_Request_Status2__c, Service_Request_Status_Updated_Date__c
            FROM WOHI_Collaborator_Visit__c WHERE Id = :sr.WOHI_Collaborator_Visit__c
        ];
        System.assertEquals(Date.today(), visit.Service_Request_Status_Updated_Date__c);
        System.assertEquals(Date.newInstance(2026, 10, 1), visit.Start_Date__c);
        System.assertEquals('Change Request', visit.Service_Request_Status2__c);
    }

    private static Service_Request__c maternityRequest(Decimal leaveDays) {
        Proposal__c proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Maternity';
        sr.Active_Grant__c = proposal.Id;
        // Leave_Duration_in_Days__c on the request is a formula: To - From
        if (leaveDays != null) {
            sr.From__c = Date.newInstance(2026, 10, 1);
            sr.To__c = sr.From__c.addDays(Integer.valueOf(leaveDays));
        }
        update sr;
        return sr;
    }

    @isTest
    static void decide_acceptMaternityCopiesLeaveDaysToProposal() {
        Service_Request__c sr = maternityRequest(30);
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        Proposal__c p = [
            SELECT Leave_Duration_in_Days__c, Extended_End_Date__c FROM Proposal__c WHERE Id = :[SELECT Active_Grant__c FROM Service_Request__c WHERE Id = :sr.Id].Active_Grant__c
        ];
        System.assertEquals(30, p.Leave_Duration_in_Days__c);
        System.assertEquals(Date.newInstance(2026, 10, 31), p.Extended_End_Date__c);
    }

    @isTest
    static void decide_acceptMaternityWithoutLeaveDaysFails() {
        Service_Request__c sr = maternityRequest(null);
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals('Pending', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        }
    }

    @isTest
    static void decide_rejectMaternityLeavesProposalUntouched() {
        Service_Request__c sr = maternityRequest(30);
        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'No', null);
        Proposal__c p = [
            SELECT Leave_Duration_in_Days__c FROM Proposal__c WHERE Id = :[SELECT Active_Grant__c FROM Service_Request__c WHERE Id = :sr.Id].Active_Grant__c
        ];
        System.assertEquals(null, p.Leave_Duration_in_Days__c);
    }

    // Host Institution Transfer on a proposal with its current Host + Participant (Active) and, when
    // withNewRecords, the ones added at the Service Request (Inactive, Added at Service Request).
    private static Service_Request__c hostTransferRequest(Boolean withNewRecords) {
        Proposal__c proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;
        Account oldHost = new Account(Name = 'Old Host');
        Account newHost = new Account(Name = 'New Host');
        insert new List<Account>{ oldHost, newHost };
        // a participant's Account is the Host it belongs to
        Contact oldPerson = new Contact(LastName = 'Old Sponsor', AccountId = oldHost.Id);
        Contact newPerson = new Contact(LastName = 'New Sponsor', AccountId = newHost.Id);
        insert new List<Contact>{ oldPerson, newPerson };
        Applicant_Host_Association__c oldAha = new Applicant_Host_Association__c(
            Proposal__c = proposal.Id, Host__c = oldHost.Id, Status__c = 'Active', Added_at_Service_Request__c = false
        );
        insert oldAha;
        insert new Proposal_Participant_Association__c(
            Proposal__c = proposal.Id, Participant__c = oldPerson.Id, Status__c = 'Active', Added_at_Service_Request__c = false
        );
        if (withNewRecords) {
            // the new AHA is tagged with the old one it replaces
            insert new Applicant_Host_Association__c(
                Proposal__c = proposal.Id, Host__c = newHost.Id, Status__c = 'Inactive', Added_at_Service_Request__c = true,
                Old_AhaId__c = oldAha.Id
            );
            insert new Proposal_Participant_Association__c(
                Proposal__c = proposal.Id, Participant__c = newPerson.Id, Status__c = 'Inactive', Added_at_Service_Request__c = true
            );
        }
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Host Institution Transfer (HIT)';
        sr.Active_Grant__c = proposal.Id;
        update sr;
        return sr;
    }

    @isTest
    static void decide_acceptHostTransferSwapsHostAndParticipant() {
        Service_Request__c sr = hostTransferRequest(true);
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        for (Applicant_Host_Association__c aha : [SELECT Status__c, Added_at_Service_Request__c FROM Applicant_Host_Association__c]) {
            System.assertEquals(aha.Added_at_Service_Request__c ? 'Active' : 'Inactive', aha.Status__c);
        }
        for (Proposal_Participant_Association__c ppa : [SELECT Status__c, Added_at_Service_Request__c FROM Proposal_Participant_Association__c]) {
            System.assertEquals(ppa.Added_at_Service_Request__c ? 'Active' : 'Inactive', ppa.Status__c);
        }
        System.assertEquals('Accept', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
    }

    @isTest
    static void decide_acceptHostTransferWithoutNewRecordsFails() {
        Service_Request__c sr = hostTransferRequest(false);
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals('Pending', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        }
        System.assertEquals('Active', [SELECT Status__c FROM Applicant_Host_Association__c LIMIT 1].Status__c);
    }

    // The Accept is refused (AuraHandledException; its text is not asserted because getMessage() is generic in tests) and
    // nothing changed: the request is still Pending and no Host / Participant was swapped.
    private static void assertHostTransferRefused(Service_Request__c sr) {
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
        System.assertEquals('Pending', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        // nothing was swapped
        System.assertEquals(1, [SELECT COUNT() FROM Applicant_Host_Association__c WHERE Status__c = 'Active']);
        System.assertEquals(1, [SELECT COUNT() FROM Proposal_Participant_Association__c WHERE Status__c = 'Active']);
    }

    @isTest
    static void decide_acceptHostTransferNeedsTheNewAhaToBeTaggedWithTheOldAha() {
        Service_Request__c sr = hostTransferRequest(true);
        Applicant_Host_Association__c newAha = [SELECT Id FROM Applicant_Host_Association__c WHERE Added_at_Service_Request__c = true];
        newAha.Old_AhaId__c = null;
        update newAha;
        assertHostTransferRefused(sr);
    }

    @isTest
    static void decide_acceptHostTransferNeedsTheOldAhaToBeActiveAndNotAddedAtAServiceRequest() {
        Service_Request__c sr = hostTransferRequest(true);
        Applicant_Host_Association__c oldAha = [SELECT Id FROM Applicant_Host_Association__c WHERE Added_at_Service_Request__c = false];
        oldAha.Status__c = 'Inactive';
        update oldAha;
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
        System.assertEquals('Pending', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        // the new AHA was not activated either
        System.assertEquals(0, [SELECT COUNT() FROM Applicant_Host_Association__c WHERE Status__c = 'Active']);
    }

    @isTest
    static void decide_acceptHostTransferUsesTheParticipantsAccountToPickOldAndNewParticipants() {
        Service_Request__c sr = hostTransferRequest(true);
        // an Active participant of another Account (not the old host) must stay Active
        Account other = new Account(Name = 'Other Institute');
        insert other;
        Contact bystander = new Contact(LastName = 'Bystander', AccountId = other.Id);
        insert bystander;
        Proposal_Participant_Association__c bystanderPpa = new Proposal_Participant_Association__c(
            Proposal__c = sr.Active_Grant__c, Participant__c = bystander.Id, Status__c = 'Active', Added_at_Service_Request__c = false
        );
        insert bystanderPpa;

        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);

        System.assertEquals('Active', [SELECT Status__c FROM Proposal_Participant_Association__c WHERE Id = :bystanderPpa.Id].Status__c);
        System.assertEquals('Inactive', [SELECT Status__c FROM Proposal_Participant_Association__c WHERE Participant__r.LastName = 'Old Sponsor'].Status__c);
        System.assertEquals('Active', [SELECT Status__c FROM Proposal_Participant_Association__c WHERE Participant__r.LastName = 'New Sponsor'].Status__c);
    }

    @isTest
    static void decide_acceptHostTransferSwapsOnlyTheHostWhenNoParticipantMatches() {
        Service_Request__c sr = hostTransferRequest(true);
        // the new participant is not of the new host, so it is not swapped; the old participant still is
        Account other = new Account(Name = 'Other Institute');
        insert other;
        Contact newPerson = [SELECT Id FROM Contact WHERE LastName = 'New Sponsor'];
        newPerson.AccountId = other.Id;
        update newPerson;

        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);

        System.assertEquals('Accept', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        System.assertEquals('Active', [SELECT Status__c FROM Applicant_Host_Association__c WHERE Host__r.Name = 'New Host'].Status__c);
        System.assertEquals('Inactive', [SELECT Status__c FROM Applicant_Host_Association__c WHERE Host__r.Name = 'Old Host'].Status__c);
        System.assertEquals('Inactive', [SELECT Status__c FROM Proposal_Participant_Association__c WHERE Participant__r.LastName = 'Old Sponsor'].Status__c);
        System.assertEquals('Inactive', [SELECT Status__c FROM Proposal_Participant_Association__c WHERE Participant__r.LastName = 'New Sponsor'].Status__c);
    }

    @isTest
    static void decide_acceptHostTransferWorksWithoutAnyParticipants() {
        Service_Request__c sr = hostTransferRequest(true);
        delete [SELECT Id FROM Proposal_Participant_Association__c];

        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);

        System.assertEquals('Accept', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        System.assertEquals('Active', [SELECT Status__c FROM Applicant_Host_Association__c WHERE Host__r.Name = 'New Host'].Status__c);
        System.assertEquals('Inactive', [SELECT Status__c FROM Applicant_Host_Association__c WHERE Host__r.Name = 'Old Host'].Status__c);
    }

    @isTest
    static void decide_acceptHostTransferPicksTheNewAhaByTheProposedNewHostName() {
        Service_Request__c sr = hostTransferRequest(true);
        Applicant_Host_Association__c oldAha = [SELECT Id FROM Applicant_Host_Association__c WHERE Added_at_Service_Request__c = false];
        Account rival = new Account(Name = 'Rival Host');
        insert rival;
        Applicant_Host_Association__c rivalAha = new Applicant_Host_Association__c(
            Proposal__c = sr.Active_Grant__c, Host__c = rival.Id, Status__c = 'Inactive', Added_at_Service_Request__c = true, Old_AhaId__c = oldAha.Id
        );
        insert rivalAha;

        // two candidates and no name to tell them apart: refused
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals('Pending', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        }

        // the request names its new host: that one is swapped, the other stays Inactive
        sr.Name_of_Proposed_New_Host_institution__c = 'new host';
        update sr;
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        System.assertEquals('Inactive', [SELECT Status__c FROM Applicant_Host_Association__c WHERE Id = :rivalAha.Id].Status__c);
        System.assertEquals('Active', [SELECT Status__c FROM Applicant_Host_Association__c WHERE Host__r.Name = 'New Host'].Status__c);
        System.assertEquals('Inactive', [SELECT Status__c FROM Applicant_Host_Association__c WHERE Id = :oldAha.Id].Status__c);
    }

    @isTest
    static void decide_rejectHostTransferLeavesHostAndParticipantUntouched() {
        Service_Request__c sr = hostTransferRequest(true);
        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'No', null);
        System.assertEquals(1, [SELECT COUNT() FROM Applicant_Host_Association__c WHERE Status__c = 'Active' AND Added_at_Service_Request__c = false]);
        System.assertEquals(1, [SELECT COUNT() FROM Proposal_Participant_Association__c WHERE Status__c = 'Inactive' AND Added_at_Service_Request__c = true]);
    }

    @isTest
    static void getServiceRequests_includesMaternityFields() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Maternity';
        sr.From__c = Date.newInstance(2026, 11, 1);
        sr.To__c = Date.newInstance(2027, 2, 1);
        sr.Rejoin_Date__c = Date.newInstance(2027, 2, 2);
        sr.Justification_for_Extension__c = 'Maternity leave';
        update sr;
        ServiceRequestApprovalController.RequestRow row = ServiceRequestApprovalController.getServiceRequests()[0];
        System.assertEquals(Date.newInstance(2026, 11, 1), row.fromDate);
        System.assertEquals(Date.newInstance(2027, 2, 1), row.toDate);
        System.assertEquals(Date.newInstance(2027, 2, 2), row.rejoinDate);
        System.assertEquals('Maternity leave', row.justification);
    }

    @isTest
    static void getDocuments_returnsDocumentsOfTheRequest() {
        Service_Request__c sr = fetch();
        insert new List<User_Documents__c>{
            new User_Documents__c(Service_Request__c = sr.Id, User_Document_Name__c = 'Medical Certificate', URL__c = 'https://example.com/a.pdf'),
            new User_Documents__c(Service_Request__c = sr.Id, Title__c = 'Letter', Document_Link__c = 'https://example.com/b.pdf')
        };
        List<ServiceRequestApprovalController.DocumentRow> docs = ServiceRequestApprovalController.getDocuments(sr.Id);
        System.assertEquals(2, docs.size());
        System.assertEquals('Medical Certificate', docs[0].name);
        System.assertEquals('https://example.com/a.pdf', docs[0].url);
        System.assertEquals('Letter', docs[1].name);
        System.assertEquals('https://example.com/b.pdf', docs[1].url);
    }

    @isTest
    static void getHostTransferDetails_returnsNewHostParticipantsAndDocuments() {
        Service_Request__c sr = hostTransferRequest(true);
        sr.Name_of_Proposed_New_Host_institution__c = 'new host';
        update sr;
        Account newHost = [SELECT Id FROM Account WHERE Name = 'New Host' LIMIT 1];
        newHost.District__c = 'Bengaluru';
        newHost.BillingCity = 'Bengaluru';
        newHost.BillingState = 'Karnataka';
        newHost.BillingCountry = 'India';
        newHost.BillingPostalCode = '560001';
        newHost.Phone = '+919876543210';
        update newHost;
        Applicant_Host_Association__c aha = [SELECT Id FROM Applicant_Host_Association__c WHERE Added_at_Service_Request__c = true LIMIT 1];
        aha.Is_the_Host_Instituition_not_for_profit__c = 'Yes';
        update aha;
        Proposal_Participant_Association__c ppa = [SELECT Id FROM Proposal_Participant_Association__c WHERE Added_at_Service_Request__c = true LIMIT 1];
        ppa.Roles__c = 'Sponsor';
        update ppa;
        insert new User_Documents__c(
            Service_Request__c = sr.Id, Title__c = 'Sponsor Support Letter', User_Document_Name__c = 'Letter.pdf', URL__c = 'https://example.com/l.pdf'
        );

        ServiceRequestApprovalController.HostTransferDetails details = ServiceRequestApprovalController.getHostTransferDetails(sr.Id);

        System.assertEquals('New Host', details.host.name);
        System.assertEquals('Bengaluru', details.host.district);
        System.assertEquals('Karnataka', details.host.state);
        System.assertEquals('560001', details.host.pincode);
        System.assertEquals('Yes', details.host.isNonProfit);
        System.assertEquals(1, details.participants.size());
        System.assertEquals('Sponsor', details.participants[0].role);
        System.assertEquals('New Sponsor', details.participants[0].name);
        System.assertEquals(1, details.documents.size());
        System.assertEquals('Sponsor Support Letter', details.documents[0].title);
    }

    @isTest
    static void getHostTransferDetails_withoutProposalReturnsOnlyDocuments() {
        Service_Request__c sr = fetch();
        ServiceRequestApprovalController.HostTransferDetails details = ServiceRequestApprovalController.getHostTransferDetails(sr.Id);
        System.assertEquals(null, details.host);
        System.assertEquals(0, details.participants.size());
        System.assertEquals(0, details.documents.size());
        try {
            ServiceRequestApprovalController.getHostTransferDetails(null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    // Extension Request: accepting copies the request's Proposal Extended Date onto the Proposal
    @isTest
    static void decide_acceptExtensionCopiesTheExtendedDateToTheProposal() {
        Proposal__c proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Extension Request';
        sr.Active_Grant__c = proposal.Id;
        sr.Proposal_Extended_Date__c = Date.newInstance(2027, 5, 30);
        update sr;

        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);

        System.assertEquals(Date.newInstance(2027, 5, 30), [SELECT Proposal_Extended_Date__c FROM Proposal__c WHERE Id = :proposal.Id].Proposal_Extended_Date__c);
    }

    @isTest
    static void decide_rejectExtensionLeavesTheProposalAlone() {
        Proposal__c proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Extension Request';
        sr.Active_Grant__c = proposal.Id;
        sr.Proposal_Extended_Date__c = Date.newInstance(2027, 5, 30);
        update sr;

        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'No', null);

        System.assertEquals(null, [SELECT Proposal_Extended_Date__c FROM Proposal__c WHERE Id = :proposal.Id].Proposal_Extended_Date__c);
    }

    @isTest
    static void decide_acceptExtensionWithoutADateOrProposalIsRefused() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Extension Request';
        update sr;
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
        System.assertEquals('Pending', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
    }

    // Extension Request View popup: the request's own fields + the proposal's milestones, patents and publications
    @isTest
    static void getExtensionDetails_returnsTheRequestAndTheProposalData() {
        Proposal__c proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;
        Contact coordinator = new Contact(FirstName = 'Co', LastName = 'Ordinator');
        insert coordinator;
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c(
            Proposal__c = proposal.Id, Contact__c = coordinator.Id, Is_Coordinator__c = true
        );
        insert apa;
        insert new Project_Milestone__c(
            Proposal__c = proposal.Id, Milestone__c = 'Milestone 1', Deliverables_mapped_to_the_objective__c = 'Isolation',
            Start_Date__c = Date.newInstance(2026, 9, 1), End_Date__c = Date.newInstance(2026, 11, 26),
            Location_Expected_to_Deliver_Milestone__c = 'IIT Delhi'
        );
        insert new Patents__c(
            Applicant_Proposal_Association__c = apa.Id, Title__c = 'Test Title', Inventors__c = 'Test',
            Granting_Agency_Country__c = 'Indian agency', Patent_Number__c = '12', Filing_Granted_Date__c = Date.newInstance(2026, 9, 1)
        );
        insert new Publications__c(
            Applicant_Proposal_Association__c = apa.Id, Title__c = 'Test Pub', Number_of_citations_at_present__c = 1,
            Author_Names__c = 'test author', Journal_Name__c = 'Test Journal Name', PMID_DOI_URL__c = 'PMID'
        );
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Extension Request';
        sr.Active_Grant__c = proposal.Id;
        sr.Proposal_Extended_Date__c = Date.newInstance(2027, 5, 30);
        sr.Justification_the_extension_request__c = '<p>Because</p>';
        sr.Provide_an_explanation_for_delay__c = 'Delay';
        sr.Transition_plan_of_research_activity__c = 'Plan';
        sr.Justification_for_Extension__c = 'Justify';
        update sr;
        Extended_Request__c aim = new Extended_Request__c(Service_Request__c = sr.Id, Aim__c = 'aim-01');
        insert aim;
        insert new List<Monthly_Wise_Plan__c>{
            new Monthly_Wise_Plan__c(Extended_Request__c = aim.Id, Month__c = 1, Description__c = 'value1'),
            new Monthly_Wise_Plan__c(Extended_Request__c = aim.Id, Month__c = 2, Description__c = 'value2')
        };
        insert new Financial_Support__c(
            Service_Request__c = sr.Id, Finance_Head__c = 'Staff', Estimated_Exp_Till_Current_End_Date__c = 300000, Project_Exp_Extension_Period__c = 12000
        );

        ServiceRequestApprovalController.ExtensionDetails d = ServiceRequestApprovalController.getExtensionDetails(sr.Id);

        // proposalEndDate is a formula of the Proposal's scheme duration: blank here
        System.assertEquals(null, d.proposalEndDate);
        System.assertEquals(Date.newInstance(2027, 5, 30), d.extensionRequestedTo);
        System.assertEquals('<p>Because</p>', d.justificationOfExtension);
        System.assertEquals('Delay', d.explanationForDelay);
        System.assertEquals('Plan', d.transitionPlan);
        System.assertEquals('Justify', d.justification);
        System.assertEquals(1, d.aims.size());
        System.assertEquals(2, d.aims[0].months.size());
        System.assertEquals('value2', d.aims[0].months[1].description);
        System.assertEquals(1, d.financialSupport.size());
        System.assertEquals(12000, d.financialSupport[0].projectExpExtensionPeriod);
        System.assertEquals(1, d.milestones.size());
        System.assertEquals('IIT Delhi', d.milestones[0].location);
        System.assertEquals(1, d.patents.size());
        System.assertEquals('Indian agency', d.patents[0].grantingAgency);
        System.assertEquals(1, d.publications.size());
        System.assertEquals('Test Journal Name', d.publications[0].journalName);
    }

    @isTest
    static void getExtensionDetails_withNothingElseOnTheProposalOrNoId() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Extension Request';
        update sr;
        ServiceRequestApprovalController.ExtensionDetails d = ServiceRequestApprovalController.getExtensionDetails(sr.Id);
        System.assertEquals(0, d.aims.size());
        System.assertEquals(0, d.milestones.size());
        System.assertEquals(0, d.patents.size());
        try {
            ServiceRequestApprovalController.getExtensionDetails(null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    // Sponsor / Supervisor Change: the request points at the new PPA, which points at the old PPA it replaces
    private static Service_Request__c participantChangeRequest() {
        Proposal__c proposal = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert proposal;
        Account institute = new Account(Name = 'IIT Kharagpur');
        insert institute;
        Contact oldPerson = new Contact(
            Salutation = 'Dr.', FirstName = 'Kartik', LastName = 'Old Sponsor', AccountId = institute.Id, Email = 'old@example.com',
            Phone = '111', Department = 'Physics', Position__c = 'Professor', Nationality__c = 'India', Gender__c = 'Male'
        );
        Contact newPerson = new Contact(FirstName = 'Deepa', LastName = 'New Sponsor', AccountId = institute.Id, Email = 'new@example.com');
        insert new List<Contact>{ oldPerson, newPerson };
        Proposal_Participant_Association__c oldPpa = new Proposal_Participant_Association__c(
            Proposal__c = proposal.Id, Participant__c = oldPerson.Id, Roles__c = 'Sponsor', Status__c = 'Active', Added_at_Service_Request__c = false
        );
        insert oldPpa;
        Proposal_Participant_Association__c newPpa = new Proposal_Participant_Association__c(
            Proposal__c = proposal.Id, Participant__c = newPerson.Id, Roles__c = 'Sponsor', Status__c = 'Inactive',
            Added_at_Service_Request__c = true, Old_PPA__c = oldPpa.Id
        );
        insert newPpa;
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Sponsor / Supervisor Change';
        sr.Active_Grant__c = proposal.Id;
        sr.Proposal_Participant_Association__c = newPpa.Id;
        update sr;
        return sr;
    }

    @isTest
    static void getParticipantChangeDetails_returnsTheReplacedAndTheNewParticipant() {
        Service_Request__c sr = participantChangeRequest();

        ServiceRequestApprovalController.ParticipantChangeDetails details = ServiceRequestApprovalController.getParticipantChangeDetails(sr.Id);

        System.assertEquals('Sponsor', details.role);
        System.assertEquals('Dr. Kartik Old Sponsor', details.oldParticipant.name);
        System.assertEquals('old@example.com', details.oldParticipant.email);
        System.assertEquals('111', details.oldParticipant.phone);
        System.assertEquals('IIT Kharagpur', details.oldParticipant.institution);
        System.assertEquals('Physics', details.oldParticipant.department);
        System.assertEquals('Professor', details.oldParticipant.currentPosition);
        System.assertEquals('India', details.oldParticipant.nationality);
        System.assertEquals('Male', details.oldParticipant.gender);
        System.assertEquals('Active', details.oldParticipant.ppaStatus);
        System.assertEquals('Deepa New Sponsor', details.newParticipant.name); // no salutation: the name alone
        System.assertEquals('Inactive', details.newParticipant.ppaStatus);
    }

    @isTest
    static void getParticipantChangeDetails_withoutAnOldParticipantOrWithoutAPpa() {
        Service_Request__c sr = participantChangeRequest();
        Proposal_Participant_Association__c newPpa = [SELECT Id FROM Proposal_Participant_Association__c WHERE Added_at_Service_Request__c = true];
        newPpa.Old_PPA__c = null;
        update newPpa;
        ServiceRequestApprovalController.ParticipantChangeDetails noOld = ServiceRequestApprovalController.getParticipantChangeDetails(sr.Id);
        System.assertEquals(null, noOld.oldParticipant);
        System.assertEquals('Deepa New Sponsor', noOld.newParticipant.name);

        sr.Proposal_Participant_Association__c = null;
        update sr;
        ServiceRequestApprovalController.ParticipantChangeDetails none = ServiceRequestApprovalController.getParticipantChangeDetails(sr.Id);
        System.assertEquals(null, none.newParticipant);
        System.assertEquals(null, none.oldParticipant);

        try {
            ServiceRequestApprovalController.getParticipantChangeDetails(null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @isTest
    static void getServiceRequests_includesTheParticipantChangeColumns() {
        participantChangeRequest();

        ServiceRequestApprovalController.RequestRow row = ServiceRequestApprovalController.getServiceRequests()[0];

        System.assertEquals('Sponsor', row.participantRole);
        System.assertEquals('Deepa New Sponsor', row.newParticipant);
        System.assertEquals('Kartik Old Sponsor', row.replacedParticipant);
    }

    @isTest
    static void getServiceRequests_otherTypesHaveNoParticipantColumns() {
        ServiceRequestApprovalController.RequestRow row = ServiceRequestApprovalController.getServiceRequests()[0];
        System.assertEquals(null, row.participantRole);
        System.assertEquals(null, row.newParticipant);
        System.assertEquals(null, row.replacedParticipant);
    }

    // ---------------- Sponsor / Supervisor Change: Accept swaps the old and the new Participant ----------------

    private static String ppaStatusOf(String lastName) {
        return [SELECT Status__c FROM Proposal_Participant_Association__c WHERE Participant__r.LastName = :lastName].Status__c;
    }

    private static void assertParticipantChangeRefused(Service_Request__c sr) {
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assert(true);   // its text is not asserted: getMessage() is generic in tests
        }
        System.assertEquals('Pending', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        // nothing was swapped
        System.assertEquals('Active', ppaStatusOf('Old Sponsor'));
        System.assertEquals('Inactive', ppaStatusOf('New Sponsor'));
    }

    @isTest
    static void decide_acceptParticipantChangeSwapsTheOldAndTheNewPpa() {
        Service_Request__c sr = participantChangeRequest();
        // another Active participant of the proposal must stay as it is
        Contact bystander = new Contact(LastName = 'Bystander');
        insert bystander;
        insert new Proposal_Participant_Association__c(
            Proposal__c = sr.Active_Grant__c, Participant__c = bystander.Id, Roles__c = 'Supervisor', Status__c = 'Active', Added_at_Service_Request__c = false
        );

        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);

        System.assertEquals('Accept', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        System.assertEquals('Inactive', ppaStatusOf('Old Sponsor'));
        System.assertEquals('Active', ppaStatusOf('New Sponsor'));
        System.assertEquals('Active', ppaStatusOf('Bystander'));
    }

    @isTest
    static void decide_rejectParticipantChangeLeavesBothPpasUntouched() {
        Service_Request__c sr = participantChangeRequest();

        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'Not needed', null);

        System.assertEquals('Reject', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        System.assertEquals('Active', ppaStatusOf('Old Sponsor'));
        System.assertEquals('Inactive', ppaStatusOf('New Sponsor'));
    }

    @isTest
    static void decide_acceptParticipantChangeRefusedWithoutAnOldPpa() {
        Service_Request__c sr = participantChangeRequest();
        Proposal_Participant_Association__c newPpa = [SELECT Id FROM Proposal_Participant_Association__c WHERE Added_at_Service_Request__c = true];
        newPpa.Old_PPA__c = null;
        update newPpa;
        assertParticipantChangeRefused(sr);
    }

    @isTest
    static void decide_acceptParticipantChangeRefusedWithoutAPpaOnTheRequest() {
        Service_Request__c sr = participantChangeRequest();
        sr.Proposal_Participant_Association__c = null;
        update sr;
        assertParticipantChangeRefused(sr);
    }

    @isTest
    static void decide_acceptParticipantChangeRefusedWhenTheOldPpaIsOfAnotherProposal() {
        Service_Request__c sr = participantChangeRequest();
        Proposal__c other = new Proposal__c(Requested_Start_Date__c = Date.newInstance(2026, 10, 1));
        insert other;
        Proposal_Participant_Association__c oldPpa = [SELECT Id FROM Proposal_Participant_Association__c WHERE Added_at_Service_Request__c = false];
        oldPpa.Proposal__c = other.Id;
        update oldPpa;
        assertParticipantChangeRefused(sr);
    }

    @isTest
    static void getServiceRequests_includesClosureDate() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Closure of Grant';
        sr.Fellowship_Closure_date__c = Date.newInstance(2026, 12, 31);
        update sr;
        System.assertEquals(Date.newInstance(2026, 12, 31), ServiceRequestApprovalController.getServiceRequests()[0].closureDate);
    }

    @isTest
    static void getServiceRequests_includesJoiningReportFields() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Joining Report';
        sr.Support_Joining_at__c = 'Different Host Institution';
        sr.Joined_Date__c = Date.newInstance(2026, 12, 1);
        sr.Name_of_organization__c = 'Acme Labs';
        sr.Designation__c = 'Scientist';
        sr.Gross_monthly_salary__c = 85000;
        update sr;
        ServiceRequestApprovalController.RequestRow row = ServiceRequestApprovalController.getServiceRequests()[0];
        System.assertEquals('Different Host Institution', row.supportJoiningAt);
        System.assertEquals(Date.newInstance(2026, 12, 1), row.joinedDate);
        System.assertEquals('Acme Labs', row.organizationName);
        System.assertEquals('Scientist', row.designation);
        System.assertEquals(85000, row.grossMonthlySalary);
    }

    @isTest
    static void getServiceRequests_includesGeneralRequestFields() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'General Request (\u201cAny Other\u201d)';
        sr.General_Request_Type__c = 'Lab space';
        sr.Details__c = 'Need additional lab space for the project.';
        update sr;
        ServiceRequestApprovalController.RequestRow row = ServiceRequestApprovalController.getServiceRequests()[0];
        System.assertEquals('Lab space', row.generalRequestType);
        System.assertEquals('Need additional lab space for the project.', row.details);
    }

    @isTest
    static void getServiceRequests_includesEthicsApprovalFields() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Ethics Approval Management';
        sr.Acknowledgement_Declaration__c = true;
        sr.Ref_No_Communication_no_of_Final_IEC__c = 'IEC/2026/118';
        sr.Name_of_the_Institution_where_the_work__c = 'AIIMS Delhi';
        sr.Nature_of_Work_Type_of_Study__c = 'Clinical study';
        sr.From__c = Date.newInstance(2026, 11, 1);
        sr.To__c = Date.newInstance(2027, 10, 31);
        update sr;
        ServiceRequestApprovalController.RequestRow row = ServiceRequestApprovalController.getServiceRequests()[0];
        System.assertEquals(true, row.acknowledgementDeclaration);
        System.assertEquals('IEC/2026/118', row.iecReferenceNumber);
        System.assertEquals('AIIMS Delhi', row.institutionName);
        System.assertEquals('Clinical study', row.natureOfWork);
        System.assertEquals(Date.newInstance(2026, 11, 1), row.fromDate);
        System.assertEquals(Date.newInstance(2027, 10, 31), row.toDate);
    }

    @isTest
    static void getServiceRequests_includesTransferFundsFields() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Transfer Funds';
        sr.Amount_INR__c = 50000;
        sr.Justification_Reason__c = 'Move funds to consumables.';
        update sr;
        ServiceRequestApprovalController.RequestRow row = ServiceRequestApprovalController.getServiceRequests()[0];
        System.assertEquals(50000, row.amountInr);
        System.assertEquals('Move funds to consumables.', row.justificationReason);
    }

    @isTest
    static void getServiceRequests_includesHostInstitutionTransferFields() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Host Institution Transfer (HIT)';
        sr.Name_of_Proposed_New_Host_institution__c = 'New Institute';
        sr.Department__c = 'Biology';
        sr.City_Town__c = 'Pune';
        sr.State__c = 'Maharashtra';
        sr.Proposed_Start_Date_in_NHI__c = Date.newInstance(2027, 1, 5);
        sr.Considerations_led_for_this_institution__c = 'Related research.';
        sr.Existing_infrastructure_useful__c = 'Sequencing core.';
        sr.Transition_plan_of_research_activity__c = 'Phased move.';
        sr.Name_of_Sponsor_at_NHI__c = 'Dr Rao';
        sr.lFellowship_Supervisor_Name_at_NHI__c = 'Dr Iyer';
        update sr;
        ServiceRequestApprovalController.RequestRow row = ServiceRequestApprovalController.getServiceRequests()[0];
        System.assertEquals('New Institute', row.newHostInstitution);
        System.assertEquals('Biology', row.department);
        System.assertEquals('Pune', row.city);
        System.assertEquals('Maharashtra', row.state);
        System.assertEquals(Date.newInstance(2027, 1, 5), row.proposedStartDate);
        System.assertEquals('Related research.', row.considerations);
        System.assertEquals('Sequencing core.', row.infrastructure);
        System.assertEquals('Phased move.', row.transitionPlan);
        System.assertEquals('Dr Rao', row.sponsorName);
        System.assertEquals('Dr Iyer', row.supervisorName);
    }

    @isTest
    static void getServiceRequests_includesStaffModificationFields() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Staff Modification';
        sr.Target_Budget_Head_for_Reallocation__c = 'Equipment';
        sr.Enter_the_amount_required__c = 1000000;
        sr.Reallocation_Plan_Impact__c = '<p>Plan&nbsp;A &amp; B</p><p><br></p>';
        update sr;
        ServiceRequestApprovalController.RequestRow row = ServiceRequestApprovalController.getServiceRequests()[0];
        System.assertEquals('Equipment', row.targetBudgetHead);
        System.assertEquals(1000000, row.amountRequired);
        System.assertEquals('Plan A & B', row.reallocationPlan);
    }

    @isTest
    static void stripHtml_handlesBlankAndParagraphs() {
        System.assertEquals(null, ServiceRequestApprovalController.stripHtml(null));
        System.assertEquals('a b', ServiceRequestApprovalController.stripHtml('<p>a</p><p>b</p>'));
    }

    @isTest
    static void getStaffBudgets_returnsNewAndOld() {
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Staff_Budget__c oldBudget = new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id, Year_1__c = 100);
        insert oldBudget;
        Staff_Budget__c newBudget = new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id, Year_1__c = 200,
            Staff_Budget_replaced_with__c = oldBudget.Id);
        insert newBudget;
        Service_Request__c sr = fetch();
        sr.Staff_Budget__c = newBudget.Id;
        update sr;
        ServiceRequestApprovalController.StaffComparison result = ServiceRequestApprovalController.getStaffBudgets(sr.Id);
        System.assertEquals(1, result.newStaff.size());
        System.assertEquals(newBudget.Id, result.newStaff[0].id);
        System.assertEquals(1, result.oldStaff.size());
        System.assertEquals(oldBudget.Id, result.oldStaff[0].id);
    }

    @isTest
    static void getStaffBudgets_emptyWithoutStaffBudget() {
        ServiceRequestApprovalController.StaffComparison result = ServiceRequestApprovalController.getStaffBudgets(fetch().Id);
        System.assert(result.newStaff.isEmpty());
        System.assert(result.oldStaff.isEmpty());
    }

    @isTest
    static void getEquipmentBudgets_returnsNewAndOld() {
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Equipment__c oldItem = new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'Old', Quantity__c = 2, Cost_per_Item__c = 100);
        insert oldItem;
        Equipment__c newItem = new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'New', Quantity__c = 1,
            Cost_per_Item__c = 300, Old_Equipment_Id__c = oldItem.Id);
        insert newItem;
        Service_Request__c sr = fetch();
        sr.Equipment__c = newItem.Id;
        sr.What_is_the_change_proposed__c = 'Replace existing equipment';
        sr.additional_funds_required_for_change__c = '<p>Move funds</p>';
        update sr;
        ServiceRequestApprovalController.EquipmentComparison result = ServiceRequestApprovalController.getEquipmentBudgets(sr.Id);
        System.assertEquals('New', result.newEquipment[0].name);
        System.assertEquals(300, result.newEquipment[0].costPerItem);
        System.assertEquals(1, result.oldEquipment.size());
        System.assertEquals('Old', result.oldEquipment[0].name);
        ServiceRequestApprovalController.RequestRow row = ServiceRequestApprovalController.getServiceRequests()[0];
        System.assertEquals('Replace existing equipment', row.changeProposed);
        System.assertEquals('Move funds', row.additionalFunds);
    }

    @isTest
    static void decide_acceptEquipmentActivatesNewAndDeactivatesOld() {
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Equipment__c oldItem = new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'Old', Equipment_Status__c = 'Active');
        insert oldItem;
        Equipment__c newItem = new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'New',
            Equipment_Status__c = 'Inactive', Status__c = 'Change Request', Old_Equipment_Id__c = oldItem.Id);
        insert newItem;
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Equipment Modification';
        sr.Equipment__c = newItem.Id;
        update sr;
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        newItem = [SELECT Equipment_Status__c, Status__c FROM Equipment__c WHERE Id = :newItem.Id];
        System.assertEquals('Active', newItem.Equipment_Status__c);
        System.assertEquals('Accepted', newItem.Status__c);
        System.assertEquals('Inactive', [SELECT Equipment_Status__c FROM Equipment__c WHERE Id = :oldItem.Id].Equipment_Status__c);
    }

    @isTest
    static void decide_acceptDroppedEquipmentDeactivatesIt() {
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Equipment__c item = new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'Drop me',
            Equipment_Status__c = 'Active', Status__c = 'Change Request', Change_Request__c = 'Dropped');
        insert item;
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Equipment Modification';
        sr.Equipment__c = item.Id;
        update sr;
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        System.assertEquals('Inactive', [SELECT Equipment_Status__c FROM Equipment__c WHERE Id = :item.Id].Equipment_Status__c);
    }

    private static Service_Request__c staffRequest(String change, Id staffId) {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Staff Modification';
        sr.Change_Proposed_for_Staff__c = change;
        sr.Staff_Budget__c = staffId;
        update sr;
        return sr;
    }

    @isTest
    static void decide_acceptStaffReplaceActivatesNewAndDeactivatesOld() {
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Staff_Budget__c oldItem = new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id, Status__c = 'Active');
        insert oldItem;
        Staff_Budget__c newItem = new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id, Status__c = 'Inactive',
            Status_for_Change_Request__c = 'Change Request', Staff_Budget_replaced_with__c = oldItem.Id);
        insert newItem;
        Service_Request__c sr = staffRequest('Replace Existing Staff', newItem.Id);
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        newItem = [SELECT Status__c, Status_for_Change_Request__c FROM Staff_Budget__c WHERE Id = :newItem.Id];
        System.assertEquals('Active', newItem.Status__c);
        System.assertEquals('Accepted', newItem.Status_for_Change_Request__c);
        System.assertEquals('Inactive', [SELECT Status__c FROM Staff_Budget__c WHERE Id = :oldItem.Id].Status__c);
    }

    @isTest
    static void decide_acceptStaffRemoveDeactivatesIt() {
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Staff_Budget__c item = new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id, Status__c = 'Active');
        insert item;
        Service_Request__c sr = staffRequest('Remove Staff', item.Id);
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        System.assertEquals('Inactive', [SELECT Status__c FROM Staff_Budget__c WHERE Id = :item.Id].Status__c);
    }

    @isTest
    static void decide_acceptStaffAddActivatesIt() {
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Staff_Budget__c item = new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id, Status__c = 'Inactive');
        insert item;
        Service_Request__c sr = staffRequest('Add Staff', item.Id);
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        System.assertEquals('Active', [SELECT Status__c FROM Staff_Budget__c WHERE Id = :item.Id].Status__c);
    }

    @isTest
    static void decide_rejectStaffLeavesStaffUntouched() {
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Staff_Budget__c item = new Staff_Budget__c(Applicant_Proposal_Association__c = apa.Id, Status__c = 'Inactive');
        insert item;
        Service_Request__c sr = staffRequest('Add Staff', item.Id);
        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'No', null);
        System.assertEquals('Inactive', [SELECT Status__c FROM Staff_Budget__c WHERE Id = :item.Id].Status__c);
    }

    private static Service_Request__c extensionRequest(Date newStart, Date newEnd) {
        Project_Milestone__c milestone = new Project_Milestone__c(
            Start_Date__c = Date.newInstance(2026, 10, 1), End_Date__c = Date.newInstance(2026, 10, 31),
            New_Start_Date__c = newStart, New_End_Date__c = newEnd, Service_Request_Status__c = 'Under Approval'
        );
        insert milestone;
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Extension Request';
        sr.Project_Milestone__c = milestone.Id;
        update sr;
        return sr;
    }

    @isTest
    static void decide_acceptExtensionCopiesNewDatesToMilestone() {
        Service_Request__c sr = extensionRequest(Date.newInstance(2026, 11, 1), Date.newInstance(2026, 11, 20));
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        Project_Milestone__c m = [
            SELECT Start_Date__c, End_Date__c, Service_Request_Status__c, Service_Request_Status_Updated_Date__c FROM Project_Milestone__c
            WHERE Id = :[SELECT Project_Milestone__c FROM Service_Request__c WHERE Id = :sr.Id].Project_Milestone__c
        ];
        System.assertEquals(Date.today(), m.Service_Request_Status_Updated_Date__c);
        System.assertEquals('Accepted', m.Service_Request_Status__c);
        System.assertEquals(Date.newInstance(2026, 11, 1), m.Start_Date__c);
        System.assertEquals(Date.newInstance(2026, 11, 20), m.End_Date__c);
    }

    @isTest
    static void decide_acceptExtensionWithoutNewDatesFails() {
        Service_Request__c sr = extensionRequest(null, null);
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals('Pending', [SELECT Status__c FROM Service_Request__c WHERE Id = :sr.Id].Status__c);
        }
    }

    @isTest
    static void decide_rejectExtensionLeavesDatesAlone() {
        Service_Request__c sr = extensionRequest(Date.newInstance(2026, 11, 1), Date.newInstance(2026, 11, 20));
        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'No', null);
        Project_Milestone__c m = [
            SELECT Start_Date__c, End_Date__c, Service_Request_Status__c, Service_Request_Status_Updated_Date__c FROM Project_Milestone__c
            WHERE Id = :[SELECT Project_Milestone__c FROM Service_Request__c WHERE Id = :sr.Id].Project_Milestone__c
        ];
        System.assertEquals(Date.today(), m.Service_Request_Status_Updated_Date__c);
        System.assertEquals('Rejected', m.Service_Request_Status__c);
        System.assertEquals(Date.newInstance(2026, 10, 1), m.Start_Date__c);
        System.assertEquals(Date.newInstance(2026, 10, 31), m.End_Date__c);
    }

    private static Id sponsorRequest() {
        return sponsorRequest(null);
    }

    private static Id sponsorRequest(String changeRequest) {
        WOHI_Collaboration__c collaboration = new WOHI_Collaboration__c(
            FirstName__c = 'A', Service_Request_Status__c = 'Change Request', WOHI_Status__c = 'Active', Change_Request__c = changeRequest,
            Wohi_User_Document_Status__c = true
        );
        insert collaboration;
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'External Sponsor Modification (WOHI)';
        sr.WOHI_Collaboration__c = collaboration.Id;
        update sr;
        return sr.Id;
    }

    @isTest
    static void getSponsorModificationDetails_replaceShowsNewCollaborationAndOldVisits() {
        WOHI_Collaboration__c oldCollab = new WOHI_Collaboration__c(FirstName__c = 'Old', Last_Name__c = 'Sponsor', WOHI_Status__c = 'Active');
        insert oldCollab;
        insert new WOHI_Collaborator_Visit__c(WOHI_Collaboration__c = oldCollab.Id, Name__c = 'Visit One', Position__c = 'Prof');
        WOHI_Collaboration__c newCollab = new WOHI_Collaboration__c(
            FirstName__c = 'New', Last_Name__c = 'Person', Email__c = 'new@example.com', Department__c = 'Bio',
            Current_Position__c = 'Dr', WOHI_Collaboration_Replace_With__c = oldCollab.Id
        );
        insert newCollab;
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'External Sponsor Modification (WOHI)';
        sr.WOHI_Collaboration__c = newCollab.Id;
        sr.Drop_replace_external_sponsor__c = 'Replace Existing Sponsor';
        sr.Justification_Reason__c = 'Because';
        update sr;

        ServiceRequestApprovalController.SponsorModificationDetails d = ServiceRequestApprovalController.getSponsorModificationDetails(sr.Id);
        System.assertEquals('New', d.firstName);
        System.assertEquals('Person', d.lastName);
        System.assertEquals('new@example.com', d.email);
        System.assertEquals('Because', d.justification);
        System.assertEquals(1, d.visits.size());
        System.assertEquals('Visit One', d.visits[0].name);
    }

    @isTest
    static void getSponsorModificationDetails_dropShowsDroppedSponsorVisits() {
        Id srId = sponsorRequest('Dropped');
        Id collabId = [SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c;
        insert new WOHI_Collaborator_Visit__c(WOHI_Collaboration__c = collabId, Name__c = 'Visit Two');
        update new Service_Request__c(Id = srId, Drop_replace_external_sponsor__c = 'Drop Existing Sponsor', Justification_Reason__c = 'Not needed');

        ServiceRequestApprovalController.SponsorModificationDetails d = ServiceRequestApprovalController.getSponsorModificationDetails(srId);
        System.assertEquals('Drop Existing Sponsor', d.dropReplace);
        System.assertEquals('Not needed', d.justification);
        System.assertEquals(1, d.visits.size());
        try {
            ServiceRequestApprovalController.getSponsorModificationDetails(null);
            System.assert(false, 'Expected an exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @isTest
    static void decide_acceptSponsorWithoutWohiDocumentFails() {
        Id srId = sponsorRequest('Replaced');
        Id collaborationId = [SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c;
        System.assertEquals(false, ServiceRequestApprovalController.isWohiDocumentPending(srId));
        update new WOHI_Collaboration__c(Id = collaborationId, Wohi_User_Document_Status__c = false);
        System.assertEquals(true, ServiceRequestApprovalController.isWohiDocumentPending(srId));

        Boolean blocked = false;
        try {
            ServiceRequestApprovalController.decide(srId, 'Accept', null, null);
        } catch (AuraHandledException e) {
            blocked = true;
        }
        System.assert(blocked, 'Accept must be blocked until the WOHI submits the document');
        System.assertNotEquals('Accept', [SELECT Status__c FROM Service_Request__c WHERE Id = :srId].Status__c);

        // Reject does not need the document
        ServiceRequestApprovalController.decide(srId, 'Reject', 'No', null);
        System.assertEquals('Reject', [SELECT Status__c FROM Service_Request__c WHERE Id = :srId].Status__c);
    }

    @isTest
    static void decide_acceptDroppedSponsorDoesNotNeedWohiDocument() {
        Id srId = sponsorRequest('Dropped');
        Id collaborationId = [SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c;
        update new WOHI_Collaboration__c(Id = collaborationId, Wohi_User_Document_Status__c = false);
        System.assertEquals(false, ServiceRequestApprovalController.isWohiDocumentPending(srId));

        ServiceRequestApprovalController.decide(srId, 'Accept', null, null);
        System.assertEquals('Accept', [SELECT Status__c FROM Service_Request__c WHERE Id = :srId].Status__c);
    }

    @isTest
    static void decide_acceptSponsorModificationMarksCollaborationAccepted() {
        Id srId = sponsorRequest();
        ServiceRequestApprovalController.decide(srId, 'Accept', null, null);
        System.assertEquals('Accepted', [
            SELECT Service_Request_Status__c FROM WOHI_Collaboration__c
            WHERE Id = :[SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c
        ].Service_Request_Status__c);
    }

    @isTest
    static void decide_acceptSponsorSetsNotifyThroughEmail() {
        Id srId = sponsorRequest();
        ServiceRequestApprovalController.decide(srId, 'Accept', null, null);
        WOHI_Collaboration__c c = [
            SELECT Notify_through_Email__c, Re_Notify_Count__c FROM WOHI_Collaboration__c
            WHERE Id = :[SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c
        ];
        System.assertEquals(true, c.Notify_through_Email__c);
        System.assert(c.Re_Notify_Count__c == null || c.Re_Notify_Count__c == 0);
    }

    @isTest
    static void decide_acceptSponsorAlreadyNotifiedBumpsReNotifyCount() {
        Id srId = sponsorRequest();
        Id collaborationId = [SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c;
        update new WOHI_Collaboration__c(Id = collaborationId, Notify_through_Email__c = true);
        ServiceRequestApprovalController.decide(srId, 'Accept', null, null);
        WOHI_Collaboration__c c = [SELECT Notify_through_Email__c, Re_Notify_Count__c FROM WOHI_Collaboration__c WHERE Id = :collaborationId];
        System.assertEquals(true, c.Notify_through_Email__c);
        System.assertEquals(1, c.Re_Notify_Count__c);
    }

    @isTest
    static void decide_rejectSponsorDoesNotSetNotifyThroughEmail() {
        Id srId = sponsorRequest();
        ServiceRequestApprovalController.decide(srId, 'Reject', 'No', null);
        System.assertNotEquals(true, [
            SELECT Notify_through_Email__c FROM WOHI_Collaboration__c
            WHERE Id = :[SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c
        ].Notify_through_Email__c);
    }

    @isTest
    static void decide_acceptDroppedSponsorMakesCollaborationInactive() {
        Id srId = sponsorRequest('Dropped');
        ServiceRequestApprovalController.decide(srId, 'Accept', null, null);
        WOHI_Collaboration__c c = [
            SELECT Service_Request_Status__c, WOHI_Status__c FROM WOHI_Collaboration__c
            WHERE Id = :[SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c
        ];
        System.assertEquals('Accepted', c.Service_Request_Status__c);
        System.assertEquals('In-Active', c.WOHI_Status__c);
    }

    @isTest
    static void decide_acceptReplacedSponsorMakesCollaborationInactive() {
        Id srId = sponsorRequest('Replaced');
        ServiceRequestApprovalController.decide(srId, 'Accept', null, null);
        System.assertEquals('In-Active', [
            SELECT WOHI_Status__c FROM WOHI_Collaboration__c
            WHERE Id = :[SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c
        ].WOHI_Status__c);
    }

    @isTest
    static void decide_acceptSponsorWithoutChangeRequestKeepsWohiStatus() {
        Id srId = sponsorRequest();
        ServiceRequestApprovalController.decide(srId, 'Accept', null, null);
        System.assertEquals('Active', [
            SELECT WOHI_Status__c FROM WOHI_Collaboration__c
            WHERE Id = :[SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c
        ].WOHI_Status__c);
    }

    @isTest
    static void decide_rejectDroppedSponsorKeepsWohiStatus() {
        Id srId = sponsorRequest('Dropped');
        ServiceRequestApprovalController.decide(srId, 'Reject', 'No', null);
        System.assertEquals('Active', [
            SELECT WOHI_Status__c FROM WOHI_Collaboration__c
            WHERE Id = :[SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c
        ].WOHI_Status__c);
    }

    @isTest
    static void decide_rejectSponsorModificationMarksCollaborationRejected() {
        Id srId = sponsorRequest();
        ServiceRequestApprovalController.decide(srId, 'Reject', 'No', null);
        System.assertEquals('Rejected', [
            SELECT Service_Request_Status__c FROM WOHI_Collaboration__c
            WHERE Id = :[SELECT WOHI_Collaboration__c FROM Service_Request__c WHERE Id = :srId].WOHI_Collaboration__c
        ].Service_Request_Status__c);
    }

    @isTest
    static void decide_rejectEquipmentLeavesEquipmentUntouched() {
        Applicant_Proposal_Association__c apa = new Applicant_Proposal_Association__c();
        insert apa;
        Equipment__c oldItem = new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'Old', Equipment_Status__c = 'Active');
        insert oldItem;
        Equipment__c newItem = new Equipment__c(Applicant_Proposal_Association__c = apa.Id, Equipment_Name__c = 'New',
            Equipment_Status__c = 'Inactive', Old_Equipment_Id__c = oldItem.Id);
        insert newItem;
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Equipment Modification';
        sr.Equipment__c = newItem.Id;
        update sr;
        ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'No', null);
        System.assertEquals('Inactive', [SELECT Equipment_Status__c FROM Equipment__c WHERE Id = :newItem.Id].Equipment_Status__c);
        System.assertEquals('Active', [SELECT Equipment_Status__c FROM Equipment__c WHERE Id = :oldItem.Id].Equipment_Status__c);
    }

    @isTest
    static void getEquipmentBudgets_emptyWithoutEquipment() {
        ServiceRequestApprovalController.EquipmentComparison result = ServiceRequestApprovalController.getEquipmentBudgets(fetch().Id);
        System.assert(result.newEquipment.isEmpty());
        System.assert(result.oldEquipment.isEmpty());
    }

    @isTest
    static void getDocuments_namesFromFileWhenNoTitle() {
        Service_Request__c sr = fetch();
        insert new User_Documents__c(
            Service_Request__c = sr.Id,
            Document_Link__c = 'https://bucket.s3.amazonaws.com/documents/ba24fa1f-8fc2-424e-b84d-a7b6a429f898_Sponsor%20Letter.pdf?X=1'
        );
        System.assertEquals('Sponsor Letter.pdf', ServiceRequestApprovalController.getDocuments(sr.Id)[0].name);
    }

    @isTest
    static void fileNameFromUrl_fallsBack() {
        System.assertEquals('UDOC-1', ServiceRequestApprovalController.fileNameFromUrl(null, 'UDOC-1'));
        System.assertEquals('UDOC-1', ServiceRequestApprovalController.fileNameFromUrl('https://x.com/folder/', 'UDOC-1'));
        System.assertEquals('a.pdf', ServiceRequestApprovalController.fileNameFromUrl('https://x.com/a.pdf', 'UDOC-1'));
    }

    @isTest
    static void getDocuments_requiresId() {
        try {
            ServiceRequestApprovalController.getDocuments(null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @isTest
    static void decide_underApprovalCanBeActioned() {
        Service_Request__c sr = fetch();
        sr.Status__c = 'Under Approval';
        update sr;
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        System.assertEquals('Accept', fetch().Status__c);
    }

    @isTest
    static void decide_onlyPendingCanBeActioned() {
        Service_Request__c sr = fetch();
        ServiceRequestApprovalController.decide(sr.Id, 'Accept', null, null);
        try {
            ServiceRequestApprovalController.decide(sr.Id, 'Reject', 'Too late', null);
            System.assert(false, 'Expected exception');
        } catch (AuraHandledException e) {
            System.assertEquals('Accept', fetch().Status__c);
        }
    }

    // ---- Host Institution Transfer: Assigned To routing ----
    private static Service_Request__c makeHit() {
        Service_Request__c sr = fetch();
        sr.Request_Type__c = 'Host Institution Transfer (HIT)';
        update sr;
        return sr;
    }

    @isTest
    static void assignRequest_movesBetweenTeams() {
        Service_Request__c sr = makeHit();
        // blank Assigned To counts as Grant Team
        System.assertEquals(1, ServiceRequestApprovalController.getServiceRequestsAssignedTo('Grant Team').size());
        System.assertEquals(0, ServiceRequestApprovalController.getServiceRequestsAssignedTo('Finance Officer').size());

        ServiceRequestApprovalController.assignRequest(sr.Id, 'Grant Team', 'Finance Officer');
        System.assertEquals('Finance Officer', [SELECT Assigned_To__c FROM Service_Request__c WHERE Id = :sr.Id].Assigned_To__c);
        System.assertEquals(0, ServiceRequestApprovalController.getServiceRequestsAssignedTo('Grant Team').size());
        List<ServiceRequestApprovalController.RequestRow> foRows = ServiceRequestApprovalController.getServiceRequestsAssignedTo('Finance Officer');
        System.assertEquals(1, foRows.size());
        System.assertEquals('Finance Officer', foRows[0].assignedTo);

        ServiceRequestApprovalController.assignRequest(sr.Id, 'Finance Officer', 'Finance Manager');
        System.assertEquals(1, ServiceRequestApprovalController.getServiceRequestsAssignedTo('Finance Manager').size());
        ServiceRequestApprovalController.assignRequest(sr.Id, 'Finance Manager', 'Finance Officer');
        ServiceRequestApprovalController.assignRequest(sr.Id, 'Finance Officer', 'Grant Team');
        System.assertEquals(1, ServiceRequestApprovalController.getServiceRequestsAssignedTo('Grant Team').size());
    }

    @isTest
    static void assignRequest_refusesStaleOrInvalid() {
        Service_Request__c sr = makeHit();
        ServiceRequestApprovalController.assignRequest(sr.Id, 'Grant Team', 'Finance Manager');
        try {
            ServiceRequestApprovalController.assignRequest(sr.Id, 'Finance Officer', 'Grant Team');
            System.assert(false, 'stale view should be refused');
        } catch (AuraHandledException e) {
            System.assertEquals('Finance Manager', [SELECT Assigned_To__c FROM Service_Request__c WHERE Id = :sr.Id].Assigned_To__c);
        }
        try {
            ServiceRequestApprovalController.assignRequest(sr.Id, 'Finance Manager', 'Nobody');
            System.assert(false, 'unknown team should be refused');
        } catch (AuraHandledException e) {
            System.assert(true);
        }
    }

    @isTest
    static void assignRequest_refusesNonHitAndDecidedRequests() {
        Service_Request__c sr = fetch();   // no request type: not a HIT
        try {
            ServiceRequestApprovalController.assignRequest(sr.Id, 'Grant Team', 'Finance Officer');
            System.assert(false, 'non-HIT should be refused');
        } catch (AuraHandledException e) {
            System.assertNotEquals('Finance Officer', [SELECT Assigned_To__c FROM Service_Request__c WHERE Id = :sr.Id].Assigned_To__c);
        }
        sr.Request_Type__c = 'Host Institution Transfer (HIT)';
        sr.Status__c = 'Reject';
        update sr;
        try {
            ServiceRequestApprovalController.assignRequest(sr.Id, 'Grant Team', 'Finance Officer');
            System.assert(false, 'decided request should be refused');
        } catch (AuraHandledException e) {
            System.assertNotEquals('Finance Officer', [SELECT Assigned_To__c FROM Service_Request__c WHERE Id = :sr.Id].Assigned_To__c);
        }
    }
}