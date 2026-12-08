trigger ProposalTrigger on Proposal__c(before insert, before update, after insert, after update) {
	if (Trigger.isBefore && Trigger.isInsert) {
        // Defaults Proposed_Start_Date__c to the Proposal's Yearly Scheme's Round_Start_Date__c
        // at creation time, before insert so no extra DML is needed.
        ProposalTriggerHandler.setProposedStartDateFromScheme(Trigger.new);
    }
	if (Trigger.isBefore && Trigger.isUpdate) {
        // Resets Peer_Application_Stage__c to 'Draft' as soon as Proposal_Status__c
        // transitions to 'Full Application' - see method doc for details.
        ProposalTriggerHandler.resetPeerApplicationStageOnFullApplication(Trigger.new, Trigger.oldMap);
        ProposalHostStatusGuard.revertStatusIfHostNotListed(Trigger.new, Trigger.oldMap);

        // Automation stopped: the FA Eligibility tab's "Assign Reviewers" bulk button
        // (MyEligibilityChecksController.bulkAssignReviewersAndMoveToPeerReview) is now the only
        // way Proposal_Status__c moves to 'Peer Review' - it no longer advances automatically
        // just because Eligible_For_Full__c became 'Eligible'.
        // ProposalTriggerHandler.advanceToPeerReviewOnFullEligible(Trigger.new, Trigger.oldMap);

        // Collaborative Grants only (the call above skips it): Eligible_For_Full__c = 'Eligible'
        // moves the proposal to 'Committee Review' instead of 'Peer Review'.
        CollaborativeProposalTriggerHandler.advanceToCommitteeReviewOnFullEligible(Trigger.new, Trigger.oldMap);

        // Same reasoning, for the rejection side: advances Proposal_Status__c to 'Rejected'
        // as soon as Eligible_For_Prelim__c changes to 'Not Eligible'.
        ProposalTriggerHandler.advanceToRejectedOnPrelimNotEligible(Trigger.new, Trigger.oldMap);

        // Same reasoning again, for the Full/Peer side: advances Proposal_Status__c to
        // 'Rejected' as soon as Eligible_For_Full__c changes to 'Not Eligible'.
        ProposalTriggerHandler.advanceToRejectedOnPeerNotEligible(Trigger.new, Trigger.oldMap);
         ProposalTriggerHandler.captureAwardDate(Trigger.new, Trigger.oldMap);
        // At Award: records the coordinator's APA Equipment / Travel to Meeting / WOHI Allowance totals and the Installment Base Amount.
        ProposalInstallmentHandler.recordInstallmentBaseOnAward(Trigger.new, Trigger.oldMap);
        
    }
	if (Trigger.isAfter) {
        if (Trigger.isUpdate) {
            FieldHistoryTrackerUtil.trackChanges(Trigger.new, Trigger.oldMap);
            NotificationHandler.createNotifications('Proposal__c', Trigger.new);
            // Pre-Award documents submitted by the applicant -> Task + notification for the Primary GT member to verify them.
            PreAwardDocsSubmittedHandler.onSubmitted(Trigger.new, Trigger.oldMap);
            ProposalDocumentGenerationHandler.handleAwardStatus(Trigger.new, Trigger.oldMap);
            // At Award: adds the Post_Interview_Document__mdt documents to the proposal's Notes & Attachments.
            PostInterviewDocumentHandler.onAward(Trigger.new, Trigger.oldMap);
            // Applicant email for the Rejected outcome, gated on the actual transition (unlike
            // the Notification__c call above, which has no such guard).
            NotificationHandler.sendProposalRejectedEmail(Trigger.new, Trigger.oldMap);
            ProposalTriggerHandler.sendSubmissionConfirmation(Trigger.new, Trigger.oldMap);
            ProposalTriggerHandler.cloneCommitteeMember( Trigger.new,Trigger.oldMap);
            // Collaborative Grants only (the call above skips it): creates the Committee /
            // Chair / Co-chair records at 'Committee Review' instead of 'Peer Review'.
            CollaborativeProposalTriggerHandler.createCommitteeRecordsOnCommitteeReview(Trigger.new, Trigger.oldMap);
            ProposalTriggerHandler.onProposalDateCnfrmNotifCon(Trigger.new, Trigger.oldMap);
			ProposalInstallmentHandler.createQuartersOnAward(Trigger.new, Trigger.oldMap);
			// Outcome Review: when Outcome_Review_Status__c becomes 'Initiate', flips the proposal's Approved Reviewer Mappings to Initiate.
			OutcomeReviewHandler.initiateReviewerMappings(Trigger.new, Trigger.oldMap);
			// Emails the Finance Officer (SES) as soon as Proposal_Status__c becomes 'Award'.
			ProposalAwardFinanceHandler.notifyFinanceOfficer(Trigger.new, Trigger.oldMap);
			// ON HOLD (replaced by createQuartersOnAward above): ProposalInstallmentHandler.createInstallmentsOnAward(Trigger.new, Trigger.oldMap);

            // Automation stopped: Committee Reviewers are now picked manually by the Grants
            // Team (Committee Reviewer checkbox on the Proposal Committee screen /
            // proposalCommitteeList), not auto-assigned by round robin.
            // Round-robin: for Proposals that just entered 'Committee Review', pick the
            // next Threshold__c committee members from the Yearly Scheme's ring and mark
            // them on the Proposal_Committee__c records cloneCommitteeMember just created.
            // ProposalTriggerHandler.assignRoundRobinReviewers(Trigger.new, Trigger.oldMap);

            // Committee assignment email no longer fires on the Committee Review transition -
            // it now fires once, at Proposal_Committee__c creation (Peer Review stage). See
            // ProposalCommiteeTrigger -> ProposalCommitteeTriggerHandler.sendCommitteeAssignmentEmailsOnCreate.

            // Grants_Team_Response__c records are now created at Proposal insert (see the
            // after-insert block below) - this only advances Proposal_Status__c to
            // 'Eligibility Check' once the applicant actually submits.
            ProposalTriggerHandler.advanceToEligibilityCheckOnSubmit(Trigger.new, Trigger.oldMap);

            // Collaborative Grants (CDG/CCG/MCG) equivalent of the above - single-stage scheme,
            // so it advances straight to Peer_Eligibility_Check instead of 'Eligibility Check'.
            CollaborativeProposalTriggerHandler.advanceToPeerEligibilityOnSubmit(Trigger.new, Trigger.oldMap);

            // Description: This method is used to autoassign the Reviewers as soon as:
            /* 
            Runs only when Eligible_For_Prelim__c or Eligible_For_Full__c changes to 'Eligible'.
            Uses the same keyword matching logic as the Assign Reviewers component (reviewer keyword substring-matched against proposal keywords).
            If a proposal has no keywords, it skips that proposal entirely (no mappings, no emails).
            Skips reviewers that are already mapped to the proposal.
            Enforces the minimum reviewer count: 2 for Prelims / 3 for Full.
            Creates Reviewer_Mapping__c records and updates Proposal_Status__c to 'Prelim Review' or 'Peer Review'. Assignment emails no longer fire here - see ReviewerMappingTriggerHandler.handleAfterUpdate, which sends them once the Grants Team approves each reviewer.
            */
            ProposalTriggerHandler.autoAssignReviewers(Trigger.new, Trigger.oldMap);

            // Advances Proposal_Status__c from 'Prelim Review' to 'Shortlisting' as soon as
            // Prelim_Reviewer_Eligibility_Status__c changes to 'Submitted' - whether that
            // came from ReviewerMappingTriggerHandler's reviewer-count automation or a
            // manual edit directly on the Proposal.
            ProposalTriggerHandler.updateShortlistingStatus(Trigger.new, Trigger.oldMap);

            // Automation stopped: 'Peer Shortlisting' is being retired as a Proposal_Status__c
            // value (committee already gets access at Peer Review itself, so this intermediate
            // status is no longer needed) - do not re-enable without first removing the
            // picklist value deletion risk (restricted picklist - see
            // ProposalTriggerHandler.updatePeerShortlistingStatus for detail).
            // ProposalTriggerHandler.updatePeerShortlistingStatus(Trigger.new, Trigger.oldMap);

            // Notifies the Grants Team (via Grants_Team_Response__c on this proposal) when
            // Prelim_Reviewer_Eligibility_Status__c or Peer_Reviewer_Eligibility_Status__c
            // changes to 'Submitted' - same "react to the field itself" reasoning as
            // updateShortlistingStatus just above, so a direct/manual edit notifies too.
            ProposalTriggerHandler.sendReviewerEligibilityNotifications(Trigger.new, Trigger.oldMap);

            // Same reasoning again: notifies the Grants Team as soon as Proposal_Status__c
            // itself becomes 'Full Application', regardless of which path set it.
            ProposalTriggerHandler.sendFullApplicationNotifications(Trigger.new, Trigger.oldMap);

            // Notifies the Applicant (in-app Notification__c + email) as soon as
            // Proposal_Status__c itself becomes 'Full Application', regardless of which path
            // set it - same reasoning as sendFullApplicationNotifications just above, but for
            // the Applicant audience instead of the Grants Team.
            ProposalTriggerHandler.notifyApplicantOnFullApplicationEligibility(Trigger.new, Trigger.oldMap);

            // Notifies the Applicant (email, with the Supervisor's name) as soon as
            // Peer_Application_Stage__c transitions to 'Final Submit'.
            ProposalTriggerHandler.notifySupervisorFullSubmission(Trigger.new, Trigger.oldMap);

            // Asks the Supervisor/Sponsor (by RecordType) to do the Final Submit as soon as
            // Peer_Application_Stage__c transitions to 'Applicant Submitted'.
            ProposalTriggerHandler.notifySupervisorToFinalSubmit(Trigger.new, Trigger.oldMap);

            /*Sends Email To Applicant When Proposals Status Changes To Intervie and Interview Status = Pre-Interview*/
            // The interview-date invitation (SES 'X30InterviewInvitation') is no longer sent from here:
            // it fires per new Interview__c record - see InterviewTrigger -> InterviewInvitationHandler -
            // so a reschedule (second Interview, stage already 'Interview Scheduled') emails again.
            // Old: sent the 'Proposal_Invited' email automatically as soon as Proposal_Status__c changed to 'Interview'.
            // Now sent manually from the Interview Scheduled tab's "Send Email" button
            // (MyEligibilityChecksController.sendInterviewInvitationEmails, which still calls the same handler method).
            // ProposalTriggerHandler.sendInterviewInvitationEmail(Trigger.new,Trigger.oldMap);
        }
    }
     if (Trigger.isAfter && Trigger.isInsert) {
      //  ProposalTriggerHandler.generateProposalId(Trigger.newMap.keySet());
      ProposalTriggerHandler.cloneEligibilityChecklist(Trigger.new);

      // Creates the Grants_Team_Response__c records (and their child
      // Grants_Team_Response_Item__c questions, both stages) for every Grants Team Member
      // on the Proposal's Yearly Scheme, as soon as the Proposal record itself is created -
      // no longer gated on the Proposal being Submitted.
      ProposalTriggerHandler.createGrantsTeamResponses(Trigger.new);
      // Old: ProposalTriggerHandler.sendInterviewInvitationEmail(Trigger.new,null);  (invitation is now sent manually, see above)
    }
}