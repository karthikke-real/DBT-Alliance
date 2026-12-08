public with sharing class RMGrantTeamResponseSummaryController {

    // The checklist question whose answer decides a member's Eligible / Not Eligible badge.
    private static final String RECOMMENDATION_QUESTION = 'Your recommendation';
    private static final String RECOMMENDATION_ELIGIBLE = 'Eligible';

    // Same wrapper shape as GrantTeamResponseSummaryController so the existing presentational
    // c-grant-team-response-summary-body component can render it unchanged.
    public class MemberColumn {
        @AuraEnabled public String memberId;
        @AuraEnabled public String responseId;
        @AuraEnabled public String name;
        @AuraEnabled public String status;
    }

    public class AnswerCell {
        @AuraEnabled public String value;
        @AuraEnabled public String responseId;
        @AuraEnabled public Boolean isYes;
        @AuraEnabled public Boolean isNo;
        @AuraEnabled public Boolean isAnswered;
        @AuraEnabled public Boolean isNotSubmitted;
    }

    public class QuestionRow {
        @AuraEnabled public String question;
        @AuraEnabled public Integer rowNumber;
        @AuraEnabled public String section;
        @AuraEnabled public Boolean showSectionHeader;
        @AuraEnabled public List<AnswerCell> answers;
    }

    public class StageSummary {
        @AuraEnabled public String stage;
        @AuraEnabled public String subtitle;
        @AuraEnabled public Integer answeredCount;
        @AuraEnabled public Integer totalCount;
        @AuraEnabled public String answeredLabel;
        @AuraEnabled public String badgeClass;
        @AuraEnabled public String badgeIcon;
        @AuraEnabled public String cardClass;
        @AuraEnabled public String themeClass;
        @AuraEnabled public String headerIcon;
        @AuraEnabled public String iconClass;
        @AuraEnabled public List<MemberColumn> members;
        @AuraEnabled public List<QuestionRow> rows;
    }

    public class SummaryResult {
        @AuraEnabled public String proposalStatus;
        @AuraEnabled public List<StageSummary> stages;
    }

    @AuraEnabled(cacheable=true)
    public static SummaryResult getResponseSummary(Id proposalId) {
        SummaryResult result = new SummaryResult();
        result.stages = new List<StageSummary>();

        Proposal__c proposal = RMProposalStageService.getRMProposal(proposalId);
        result.proposalStatus = proposal.Proposal_Status__c;
        if (proposal.Yearly_Scheme__c == null) {
            return result;
        }

        StageSummary summary = new StageSummary();
        summary.stage = 'Eligibility Check';
        summary.members = new List<MemberColumn>();
        summary.rows = new List<QuestionRow>();

        List<Grants_Team_Response__c> responses = [
            SELECT Id, Grants_Team_Members__c, Grants_Team_Members__r.User__r.Name,
                   Grants_Team_Members__r.Grants_Team_Member_Id__c,
                   Status__c, Reason_for_Rejection_Prelim__c, Eligible_For_Prelim__c
            FROM Grants_Team_Response__c
            WHERE Proposal__c = :proposalId
        ];

        Map<Id, MemberColumn> memberByResponse = new Map<Id, MemberColumn>();
        for (Grants_Team_Response__c resp : responses) {
            MemberColumn col = new MemberColumn();
            col.memberId = resp.Grants_Team_Members__c;
            col.responseId = resp.Id;
            col.name = resolveMemberName(resp);
            col.status = resp.Status__c == 'Submitted'
                ? (resp.Eligible_For_Prelim__c == 'Conflict'
                    ? 'Conflict'
                    : (String.isNotBlank(resp.Reason_for_Rejection_Prelim__c) ? 'Not Eligible' : 'Eligible'))
                : 'Not Submitted';
            summary.members.add(col);
            memberByResponse.put(resp.Id, col);
        }

        Map<Id, List<Grants_Team_Response_Item__c>> itemsByChecklistId = new Map<Id, List<Grants_Team_Response_Item__c>>();
        if (!memberByResponse.isEmpty()) {
            for (Grants_Team_Response_Item__c item : [
                SELECT Id, Eligibility_Check_List__c, Question__c, Answer__c, Grants_Team_Response__c
                FROM Grants_Team_Response_Item__c
                WHERE Grants_Team_Response__c IN :memberByResponse.keySet()
                AND Eligibility_Check_List__c != null
            ]) {
                if (!itemsByChecklistId.containsKey(item.Eligibility_Check_List__c)) {
                    itemsByChecklistId.put(item.Eligibility_Check_List__c, new List<Grants_Team_Response_Item__c>());
                }
                itemsByChecklistId.get(item.Eligibility_Check_List__c).add(item);
            }
            // The badge follows the member's "Your recommendation" answer: "Eligible" = Eligible,
            // anything else = Not Eligible. (Conflict / Not Submitted columns are left as they are.)
            Set<Id> responsesWithRecommendation = new Set<Id>();
            for (List<Grants_Team_Response_Item__c> itemList : itemsByChecklistId.values()) {
                for (Grants_Team_Response_Item__c it : itemList) {
                    if (it.Question__c != null && RECOMMENDATION_QUESTION.equalsIgnoreCase(it.Question__c.trim())) {
                        responsesWithRecommendation.add(it.Grants_Team_Response__c);
                        MemberColumn col = memberByResponse.get(it.Grants_Team_Response__c);
                        if (col != null && col.status != 'Conflict' && col.status != 'Not Submitted') {
                            col.status = (it.Answer__c != null && RECOMMENDATION_ELIGIBLE.equalsIgnoreCase(it.Answer__c.trim()))
                                ? 'Eligible'
                                : 'Not Eligible';
                        }
                    }
                }
            }
            // Older checklists have no recommendation question: a "No" answer makes the member Not Eligible.
            for (List<Grants_Team_Response_Item__c> itemList : itemsByChecklistId.values()) {
                for (Grants_Team_Response_Item__c it : itemList) {
                    if (!responsesWithRecommendation.contains(it.Grants_Team_Response__c) && 'No'.equalsIgnoreCase(it.Answer__c)) {
                        MemberColumn col = memberByResponse.get(it.Grants_Team_Response__c);
                        if (col != null && col.status == 'Eligible') {
                            col.status = 'Not Eligible';
                        }
                    }
                }
            }
        }

        // No Stage__c filter - RM has no Prelims/Full split, so the whole checklist is shown.
        Integer rowNumber = 1;
        String previousSection = null;
        for (Eligibility_Check_List__c ecl : [
            SELECT Id, Display_Question__c, Section__c
            FROM Eligibility_Check_List__c
            WHERE Yearly_Scheme__c = :proposal.Yearly_Scheme__c
            ORDER BY Section__c ASC NULLS LAST, Sort_Order__c ASC NULLS LAST, Name ASC
        ]) {
            QuestionRow row = new QuestionRow();
            row.rowNumber = rowNumber++;
            row.question = ecl.Display_Question__c;
            // Section header is shown on the first question of each section (none when the scheme has no sections).
            row.section = ecl.Section__c;
            row.showSectionHeader = String.isNotBlank(ecl.Section__c) && ecl.Section__c != previousSection;
            previousSection = ecl.Section__c;
            row.answers = new List<AnswerCell>();

            List<Grants_Team_Response_Item__c> items = itemsByChecklistId.get(ecl.Id);
            Boolean isPrecheckRow = GrantTeamResponseItemsV2Controller.isPrecheckSection(ecl.Section__c);
            for (MemberColumn col : summary.members) {
                AnswerCell cell = new AnswerCell();
                cell.responseId = col.responseId;
                // A member who declared a conflict in the Pre-check skipped every other section.
                if ('Conflict'.equals(col.status) && !isPrecheckRow) {
                    cell.value = '—';
                } else if (items != null) {
                    for (Grants_Team_Response_Item__c it : items) {
                        if (it.Grants_Team_Response__c == col.responseId) {
                            if ('Yes'.equalsIgnoreCase(it.Answer__c)) {
                                cell.isYes = true;
                                cell.value = 'Yes';
                            } else if ('No'.equalsIgnoreCase(it.Answer__c)) {
                                cell.isNo = true;
                                cell.value = 'No';
                            } else if (String.isNotBlank(it.Answer__c)) {
                                cell.isAnswered = true;
                                cell.value = it.Answer__c;
                            }
                            break;
                        }
                    }
                }
                if (cell.value == null) {
                    cell.isNotSubmitted = true;
                    cell.value = 'Not Submitted';
                }
                row.answers.add(cell);
            }
            summary.rows.add(row);
        }

        summary.totalCount = summary.rows.size();
        summary.answeredCount = 0;
        for (QuestionRow r : summary.rows) {
            for (AnswerCell cell : r.answers) {
                if (cell.isYes == true || cell.isNo == true || cell.isAnswered == true) {
                    summary.answeredCount++;
                    break;
                }
            }
        }
        summary.answeredLabel = summary.answeredCount + ' of ' + summary.totalCount + ' answered';
        summary.themeClass = 'prelims-theme';
        summary.badgeClass = 'slds-badge prelims-badge';
        summary.badgeIcon = 'action:check';
        summary.subtitle = 'Grants Team eligibility responses for this proposal.';
        summary.cardClass = 'slds-card slds-m-top_medium ' + summary.themeClass;
        summary.headerIcon = 'utility:checklist';
        summary.iconClass = 'slds-m-right_small ' + summary.themeClass + '-icon';

        result.stages.add(summary);
        return result;
    }

    private static String resolveMemberName(Grants_Team_Response__c resp) {
        if (resp.Grants_Team_Members__r == null) {
            return 'Unknown';
        }
        if (resp.Grants_Team_Members__r.User__r != null && String.isNotBlank(resp.Grants_Team_Members__r.User__r.Name)) {
            return resp.Grants_Team_Members__r.User__r.Name;
        }
        if (String.isNotBlank(resp.Grants_Team_Members__r.Grants_Team_Member_Id__c)) {
            return resp.Grants_Team_Members__r.Grants_Team_Member_Id__c;
        }
        return 'Unknown';
    }
}