// Adds Grant Team Members to a single, already-existing Proposal. Candidate pool is every
// active User with a "Grant" role (same filter as AssignGrantsMembersForYearlyScheme, the Yearly
// Scheme version of this action) - not just users already on the Proposal's Yearly Scheme.
//
// A selected user who is NOT yet a Grants_Team_Members__c for this scheme gets one created with
// Is_Proposal_Specific__c = true - deliberately, so ProposalTriggerHandler.createGrantsTeamResponses
// skips them when auto-assigning future NEW proposals in this scheme (they were added for this
// one Proposal only, not the whole scheme). A selected user who already has a
// Grants_Team_Members__c (proposal-specific or not) reuses that same record.
//
// "Already added" (greyed out, unselectable) means the user already has a Grants_Team_Response__c
// for THIS Proposal specifically - not just scheme membership.
public with sharing class AddGrantTeamMembersToProposal {

    @AuraEnabled(cacheable=true)
    public static List<GrantsManagerUser> getSchemeMembers(Id proposalId) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal record Id is required.');
        }

        List<Proposal__c> proposals = [
            SELECT Id, Yearly_Scheme__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        if (proposals.isEmpty() || proposals[0].Yearly_Scheme__c == null) {
            return new List<GrantsManagerUser>();
        }
        Id yearlySchemeId = proposals[0].Yearly_Scheme__c;

        Map<Id, Id> memberIdByUserId = new Map<Id, Id>();
        for (Grants_Team_Members__c member : [
            SELECT Id, User__c
            FROM Grants_Team_Members__c
            WHERE Yearly_Scheme__c = :yearlySchemeId
            AND User__c != null
        ]) {
            memberIdByUserId.put(member.User__c, member.Id);
        }

        Set<Id> usersAlreadyOnProposal = new Set<Id>();
        if (!memberIdByUserId.isEmpty()) {
            Set<Id> memberIds = new Set<Id>(memberIdByUserId.values());
            for (Grants_Team_Response__c resp : [
                SELECT Grants_Team_Members__c
                FROM Grants_Team_Response__c
                WHERE Proposal__c = :proposalId
                AND Grants_Team_Members__c IN :memberIds
            ]) {
                for (Id userId : memberIdByUserId.keySet()) {
                    if (memberIdByUserId.get(userId) == resp.Grants_Team_Members__c) {
                        usersAlreadyOnProposal.add(userId);
                    }
                }
            }
        }

        List<GrantsManagerUser> results = new List<GrantsManagerUser>();
        for (User grantsManager : [
            SELECT Id, Name, Email, Username, UserRole.Name, IsActive
            FROM User
            WHERE UserRole.Name LIKE '%Grant%'
            AND IsActive = TRUE
            ORDER BY Name
        ]) {
            results.add(new GrantsManagerUser(grantsManager, usersAlreadyOnProposal.contains(grantsManager.Id)));
        }
        return results;
    }

    @AuraEnabled
    public static Integer addGrantTeamMembersToProposal(Id proposalId, List<Id> userIds) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal record Id is required.');
        }
        if (userIds == null || userIds.isEmpty()) {
            throw new AuraHandledException('Select at least one Grant Team Member.');
        }

        List<Proposal__c> proposals = [
            SELECT Id, Yearly_Scheme__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        if (proposals.isEmpty() || proposals[0].Yearly_Scheme__c == null) {
            throw new AuraHandledException('Proposal not found or has no Yearly Scheme.');
        }
        Id yearlySchemeId = proposals[0].Yearly_Scheme__c;

        Set<Id> selectedUserIds = new Set<Id>(userIds);

        Map<Id, User> usersById = new Map<Id, User>([
            SELECT Id, Name
            FROM User
            WHERE Id IN :selectedUserIds
            AND IsActive = TRUE
            AND UserRole.Name LIKE '%Grant%'
        ]);

        Map<Id, Grants_Team_Members__c> existingMemberByUserId = new Map<Id, Grants_Team_Members__c>();
        for (Grants_Team_Members__c member : [
            SELECT Id, User__c
            FROM Grants_Team_Members__c
            WHERE Yearly_Scheme__c = :yearlySchemeId
            AND User__c IN :selectedUserIds
        ]) {
            existingMemberByUserId.put(member.User__c, member);
        }

        // Create a Grants_Team_Members__c (flagged proposal-specific) for any selected user not
        // already on this scheme - see class comment for why that flag matters.
        List<Grants_Team_Members__c> newMembersToInsert = new List<Grants_Team_Members__c>();
        List<Id> newMemberUserIds = new List<Id>();
        for (Id userId : selectedUserIds) {
            if (existingMemberByUserId.containsKey(userId) || !usersById.containsKey(userId)) {
                continue;
            }
            newMembersToInsert.add(new Grants_Team_Members__c(
                Name = usersById.get(userId).Name,
                Yearly_Scheme__c = yearlySchemeId,
                User__c = userId,
                Is_Proposal_Specific__c = true
            ));
            newMemberUserIds.add(userId);
        }

        Savepoint sp = Database.setSavepoint();
        try {
            if (!newMembersToInsert.isEmpty()) {
                insert newMembersToInsert;
                for (Integer i = 0; i < newMembersToInsert.size(); i++) {
                    existingMemberByUserId.put(newMemberUserIds[i], newMembersToInsert[i]);
                }
            }

            Set<Id> relevantMemberIds = new Set<Id>();
            for (Grants_Team_Members__c member : existingMemberByUserId.values()) {
                relevantMemberIds.add(member.Id);
            }
            Set<Id> membersAlreadyOnProposal = new Set<Id>();
            if (!relevantMemberIds.isEmpty()) {
                for (Grants_Team_Response__c resp : [
                    SELECT Grants_Team_Members__c
                    FROM Grants_Team_Response__c
                    WHERE Proposal__c = :proposalId
                    AND Grants_Team_Members__c IN :relevantMemberIds
                ]) {
                    membersAlreadyOnProposal.add(resp.Grants_Team_Members__c);
                }
            }

            List<Eligibility_Check_List__c> checklists = [
                SELECT Id, Display_Question__c, Stage__c, Type__c, Response_Options__c,
                       Is_Mandatory__c, Sort_Order__c, Section__c
                FROM Eligibility_Check_List__c
                WHERE Yearly_Scheme__c = :yearlySchemeId
            ];

            List<Grants_Team_Response__c> responsesToInsert = new List<Grants_Team_Response__c>();
            for (Id userId : selectedUserIds) {
                Grants_Team_Members__c member = existingMemberByUserId.get(userId);
                if (member == null || membersAlreadyOnProposal.contains(member.Id)) {
                    continue;
                }
                responsesToInsert.add(new Grants_Team_Response__c(
                    Proposal__c = proposalId,
                    Grants_Team_Members__c = member.Id,
                    Status__c = 'Pending',
                    Assigned_Date__c = System.today(),
                    Manually_Added__c = true
                ));
            }

            if (responsesToInsert.isEmpty()) {
                throw new AuraHandledException('No new Grant Team Members to add. Selected members may already be on this Proposal.');
            }

            insert responsesToInsert;

            List<Grants_Team_Response_Item__c> itemsToInsert = new List<Grants_Team_Response_Item__c>();
            for (Grants_Team_Response__c resp : responsesToInsert) {
                for (Eligibility_Check_List__c ecl : checklists) {
                    itemsToInsert.add(new Grants_Team_Response_Item__c(
                        Grants_Team_Response__c = resp.Id,
                        Eligibility_Check_List__c = ecl.Id,
                        Question__c = ecl.Display_Question__c,
                        Type__c = ecl.Type__c,
                        Stage__c = ecl.Stage__c,
                        Response_Options__c = ecl.Response_Options__c,
                        Is_Mandatory__c = ecl.Is_Mandatory__c,
                        Sort_Order__c = ecl.Sort_Order__c,
                        Section__c = ecl.Section__c
                    ));
                }
            }
            if (!itemsToInsert.isEmpty()) {
                insert itemsToInsert;
            }

            // Reuses the same assignment notification as automatic (at-Proposal-creation)
            // Grants_Team_Response__c creation, so a manually-added member gets the identical
            // notification a member added at Proposal creation would have.
            ProposalTriggerHandler.sendNotifications(responsesToInsert);

            return responsesToInsert.size();
        } catch (Exception e) {
            Database.rollback(sp);
            if (e instanceof AuraHandledException) {
                throw e;
            }
            throw new AuraHandledException('Error adding Grant Team Members: ' + e.getMessage());
        }
    }

    public class GrantsManagerUser {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String email;
        @AuraEnabled public String username;
        @AuraEnabled public String role;
        @AuraEnabled public Boolean isActive;
        @AuraEnabled public Boolean isAlreadyAdded;

        public GrantsManagerUser(User grantsManager, Boolean isAlreadyAdded) {
            this.id = grantsManager.Id;
            this.name = grantsManager.Name;
            this.email = grantsManager.Email;
            this.username = grantsManager.Username;
            this.role = grantsManager.UserRole.Name;
            this.isActive = grantsManager.IsActive;
            this.isAlreadyAdded = isAlreadyAdded;
        }
    }
}