public with sharing class BulkCommitteeAssignmentController {

    @AuraEnabled(cacheable=true)
    public static List<OptionWrapper> getSchemeItems() {
        Map<Id, String> namesById = new Map<Id, String>();
        for (Yearly_Schemes__c ys : [
            SELECT Scheme_Items__c, Scheme_Items__r.Name
            FROM Yearly_Schemes__c
            WHERE Year__r.Is_Active__c = true
            AND Year__r.Is_Current_Year__c = true
            AND Scheme_Items__c != null
        ]) {
            namesById.put(ys.Scheme_Items__c, ys.Scheme_Items__r.Name);
        }

        List<OptionWrapper> options = new List<OptionWrapper>();
        for (Id schemeItemId : namesById.keySet()) {
            options.add(new OptionWrapper(String.valueOf(schemeItemId), namesById.get(schemeItemId)));
        }
        options.sort();
        return options;
    }

    @AuraEnabled(cacheable=true)
    public static List<OptionWrapper> getRounds(Id schemeItemId) {
        if (schemeItemId == null) {
            return new List<OptionWrapper>();
        }

        Set<Decimal> rounds = new Set<Decimal>();
        for (Yearly_Schemes__c ys : [
            SELECT Round__c
            FROM Yearly_Schemes__c
            WHERE Scheme_Items__c = :schemeItemId
            AND Year__r.Is_Active__c = true
            AND Year__r.Is_Current_Year__c = true
            AND Round__c != null
        ]) {
            rounds.add(ys.Round__c);
        }

        List<Decimal> sortedRounds = new List<Decimal>(rounds);
        sortedRounds.sort();

        List<OptionWrapper> options = new List<OptionWrapper>();
        for (Decimal round : sortedRounds) {
            String label = String.valueOf(round.intValue());
            options.add(new OptionWrapper(label, label));
        }
        return options;
    }

    @AuraEnabled
    public static List<ProposalWrapper> getProposals(Id schemeItemId, String round) {
        if (schemeItemId == null || String.isBlank(round)) {
            return new List<ProposalWrapper>();
        }

        Decimal roundValue = Decimal.valueOf(round);
        List<Proposal__c> proposals = [
            SELECT Id, Proposal_Id__c, Proposal_Status__c, Application_Stages__c
            FROM Proposal__c
            WHERE Yearly_Scheme__r.Scheme_Items__c = :schemeItemId
            AND Yearly_Scheme__r.Round__c = :roundValue
            AND Yearly_Scheme__r.Year__r.Is_Active__c = true
            AND Yearly_Scheme__r.Year__r.Is_Current_Year__c = true
            ORDER BY Proposal_Id__c ASC
            LIMIT 2000
        ];

        Map<Id, String> applicantNameByProposal = new Map<Id, String>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Proposal__c, Contact__r.Name
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposals
            AND Is_Coordinator__c = true
        ]) {
            applicantNameByProposal.put(apa.Proposal__c, apa.Contact__r.Name);
        }

        List<ProposalWrapper> results = new List<ProposalWrapper>();
        for (Proposal__c proposal : proposals) {
            results.add(new ProposalWrapper(proposal, applicantNameByProposal.get(proposal.Id)));
        }
        return results;
    }

    @AuraEnabled
    public static List<CommitteeMemberWrapper> getCommitteeMembers(Id schemeItemId, String round) {
        if (schemeItemId == null || String.isBlank(round)) {
            return new List<CommitteeMemberWrapper>();
        }

        Decimal roundValue = Decimal.valueOf(round);
        Set<Id> seenMasters = new Set<Id>();
        List<CommitteeMemberWrapper> results = new List<CommitteeMemberWrapper>();
        for (Committee_Member__c member : [
            SELECT Id, Committee_Master__c, Committee_Master__r.First_Name__c, Committee_Master__r.Last_Name__c,
                   Committee_Master__r.Organisation_Name__c
            FROM Committee_Member__c
            WHERE Yearly_Schemes__r.Scheme_Items__c = :schemeItemId
            AND Yearly_Schemes__r.Round__c = :roundValue
            AND Yearly_Schemes__r.Year__r.Is_Active__c = true
            AND Yearly_Schemes__r.Year__r.Is_Current_Year__c = true
            ORDER BY Committee_Master__r.First_Name__c ASC NULLS LAST, Committee_Master__r.Last_Name__c ASC NULLS LAST
        ]) {
            if (member.Committee_Master__c != null && !seenMasters.add(member.Committee_Master__c)) {
                continue;
            }
            results.add(new CommitteeMemberWrapper(member));
        }
        return results;
    }

    @AuraEnabled
    public static void saveCommitteeAssignments(String proposalIdsJson, String assignmentsJson) {
        List<Id> proposalIds = (List<Id>) JSON.deserialize(proposalIdsJson, List<Id>.class);
        List<AssignmentWrapper> assignments = (List<AssignmentWrapper>) JSON.deserialize(assignmentsJson, List<AssignmentWrapper>.class);

        if (proposalIds == null || proposalIds.isEmpty()) {
            throw new AuraHandledException('Select at least one proposal.');
        }
        if (assignments == null || assignments.isEmpty()) {
            throw new AuraHandledException('Select at least one committee member.');
        }

        Map<Id, Proposal__c> proposalsById = new Map<Id, Proposal__c>([
            SELECT Id, Application_Stages__c
            FROM Proposal__c
            WHERE Id IN :proposalIds
        ]);

        Set<Id> memberIds = new Set<Id>();
        for (AssignmentWrapper assignment : assignments) {
            memberIds.add(assignment.committeeMemberId);
        }

        Map<String, Proposal_Committee__c> existingByKey = new Map<String, Proposal_Committee__c>();
        for (Proposal_Committee__c pc : [
            SELECT Id, Proposal__c, Committee_Member__c
            FROM Proposal_Committee__c
            WHERE Proposal__c IN :proposalsById.keySet()
            AND Committee_Member__c IN :memberIds
        ]) {
            existingByKey.put(pc.Proposal__c + '|' + pc.Committee_Member__c, pc);
        }

        List<Proposal_Committee__c> toInsert = new List<Proposal_Committee__c>();
        List<Proposal_Committee__c> toUpdate = new List<Proposal_Committee__c>();
        for (Id proposalId : proposalsById.keySet()) {
            for (AssignmentWrapper assignment : assignments) {
                Proposal_Committee__c existing = existingByKey.get(proposalId + '|' + assignment.committeeMemberId);
                if (existing != null) {
                    existing.Type__c = assignment.type;
                    existing.Committee_Reviewer__c = assignment.committeeReviewer == true;
                    toUpdate.add(existing);
                } else {
                    toInsert.add(new Proposal_Committee__c(
                        Proposal__c = proposalId,
                        Committee_Member__c = assignment.committeeMemberId,
                        Status__c = 'Assigned',
                        Type__c = assignment.type,
                        Committee_Reviewer__c = assignment.committeeReviewer == true,
                        Application_Stages__c = proposalsById.get(proposalId).Application_Stages__c
                    ));
                }
            }
        }

        try {
            update toUpdate;
            insert toInsert;
        } catch (DmlException e) {
            throw new AuraHandledException('Unable to save committee assignments: ' + e.getDmlMessage(0));
        }
    }

    public class CommitteeMemberWrapper {
        @AuraEnabled public Id committeeMemberId;
        @AuraEnabled public String memberName;
        @AuraEnabled public String organisationName;

        public CommitteeMemberWrapper(Committee_Member__c member) {
            this.committeeMemberId = member.Id;
            List<String> parts = new List<String>();
            if (String.isNotBlank(member.Committee_Master__r?.First_Name__c)) {
                parts.add(member.Committee_Master__r.First_Name__c.trim());
            }
            if (String.isNotBlank(member.Committee_Master__r?.Last_Name__c)) {
                parts.add(member.Committee_Master__r.Last_Name__c.trim());
            }
            this.memberName = String.join(parts, ' ');
            this.organisationName = member.Committee_Master__r?.Organisation_Name__c;
        }
    }

    public class AssignmentWrapper {
        public Id committeeMemberId;
        public String type;
        public Boolean committeeReviewer;
    }

    public class ProposalWrapper {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalNumber;
        @AuraEnabled public String applicantName;
        @AuraEnabled public String proposalStatus;
        @AuraEnabled public String applicationStage;

        public ProposalWrapper(Proposal__c proposal, String applicantName) {
            this.proposalId = proposal.Id;
            this.proposalNumber = proposal.Proposal_Id__c;
            this.applicantName = applicantName;
            this.proposalStatus = proposal.Proposal_Status__c;
            this.applicationStage = proposal.Application_Stages__c;
        }
    }

    public class OptionWrapper implements Comparable {
        @AuraEnabled public String value;
        @AuraEnabled public String label;

        public OptionWrapper(String value, String label) {
            this.value = value;
            this.label = label;
        }

        public Integer compareTo(Object other) {
            return this.label.compareTo(((OptionWrapper) other).label);
        }
    }
}