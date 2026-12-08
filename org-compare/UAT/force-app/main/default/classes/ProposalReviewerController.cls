/**
 * ---------------------------------------------------------------
 * Class Name      : ProposalReviewerController
 * Author          : Ram Kumar
 * Created Date    : Sep 8, 2026
 * Description     : Proposal Reviewer Assignment
 * ---------------------------------------------------------------
 */
public with sharing class ProposalReviewerController {

    private static final Integer PAGE_SIZE = 20;

    @AuraEnabled(cacheable=true)
    public static List<String> getSchemeNameOptions() {

        Set<String> names = new Set<String>();

        for (AggregateResult ar : [
            SELECT Yearly_Scheme__r.Scheme_Items__r.Name schemeName
            FROM Proposal__c
            WHERE Proposal_Status__c IN ('Prelim Review', 'Peer Review')
            GROUP BY Yearly_Scheme__r.Scheme_Items__r.Name
            ORDER BY Yearly_Scheme__r.Scheme_Items__r.Name ASC NULLS LAST
        ]) {
            String schemeName = (String) ar.get('schemeName');
            if (String.isNotBlank(schemeName)) {
                names.add(schemeName);
            }
        }

        List<String> sortedNames = new List<String>(names);
        sortedNames.sort();
        return sortedNames;
    }

    @AuraEnabled(cacheable=true)
    public static ProposalPage getProposals(
        String cursorId,
        String direction,
        String statusFilter,
        String schemeFilter
    ) {

        Boolean isPrevious = direction == 'PREV';

        // Blank filter -> ignored
        schemeFilter = String.isBlank(schemeFilter) ? null : schemeFilter;

        Integer pageSize = PAGE_SIZE;

        // Status predicate
        String statusClause;

        if (statusFilter == 'PRELIM') {
            statusClause = 'Proposal_Status__c = \'Prelim Review\'';
        }
        else if (statusFilter == 'PEER') {
            statusClause = 'Proposal_Status__c = \'Peer Review\'';
        }
        else {
            statusClause = 'Proposal_Status__c IN (\'Prelim Review\', \'Peer Review\')';
        }

        // Optional Scheme Item name filter
        String schemeClause = schemeFilter == null
            ? ''
            : ' AND Yearly_Scheme__r.Scheme_Items__r.Name = :schemeFilter';

        // Cursor / direction
        String cursorClause = '';

        if (String.isNotBlank(cursorId)) {
            cursorClause = isPrevious ? ' AND Id > :cursorId' : ' AND Id < :cursorId';
        }

        // Default (and Next) order is DESC so the most recently created Proposal shows
        // first; Previous fetches the prior page's range in ASC (nearest-first) then
        // gets reversed below to restore descending display order, mirroring how this
        // used to work the other way around when ASC was the default.
        String orderDir = isPrevious ? 'ASC' : 'DESC';

        String recordQuery =
            'SELECT Id, Proposal_Id__c, Proposal_Status__c, Yearly_Scheme__r.Scheme_Items__r.Name ' +
            'FROM Proposal__c ' +
            'WHERE ' + statusClause + schemeClause + cursorClause + ' ' +
            'ORDER BY Id ' + orderDir + ' ' +
            'LIMIT :pageSize';

        List<Proposal__c> proposals = Database.query(recordQuery);

        if (isPrevious) {
            List<Proposal__c> reversedProposals = new List<Proposal__c>();
            for (Integer i = proposals.size() - 1; i >= 0; i--) {
                reversedProposals.add(proposals[i]);
            }
            proposals = reversedProposals;
        }

        String countQuery =
            'SELECT COUNT() FROM Proposal__c WHERE ' + statusClause + schemeClause;

        Integer totalRecords = Database.countQuery(countQuery);

        if (proposals.isEmpty()) {
            return new ProposalPage(
                new List<ProposalRow>(),
                totalRecords,
                calculateTotalPages(totalRecords),
                false,
                false,
                null,
                null
            );
        }

        Set<Id> proposalIds = new Set<Id>();
        for (Proposal__c proposal : proposals) {
            proposalIds.add(proposal.Id);
        }

        List<Applicant_Proposal_Association__c> applicantAssociations = [
            SELECT Id, Proposal__c, Contact__r.Name, Contact__r.AccountId, Contact__r.Account.Name, Is_Coordinator__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c IN :proposalIds
            AND Is_Coordinator__c = true
        ];

        Map<Id, String> applicantByProposal = new Map<Id, String>();
        Map<Id, String> applicantOrganizationByProposal = new Map<Id, String>();
        // Account Id behind the Applicant Organization column - used only to detect a
        // reviewer/applicant organization conflict, never displayed itself.
        Map<Id, Id> applicantOrganizationIdByProposal = new Map<Id, Id>();
        for (Applicant_Proposal_Association__c association : applicantAssociations) {
            if (!applicantByProposal.containsKey(association.Proposal__c)) {
                applicantByProposal.put(
                    association.Proposal__c,
                    association.Contact__r != null ? association.Contact__r.Name : ''
                );
                applicantOrganizationByProposal.put(
                    association.Proposal__c,
                    association.Contact__r != null &&
                    association.Contact__r.Account != null
                        ? association.Contact__r.Account.Name
                        : ''
                );
                applicantOrganizationIdByProposal.put(
                    association.Proposal__c,
                    association.Contact__r != null ? association.Contact__r.AccountId : null
                );
            }
        }

        // MAIN TABLE BUSINESS RULE: Prelim Review -> Ex-Grantee, Peer Review -> Peer

        List<Reviewer_Mapping__c> reviewerMappings = [
            SELECT Id, Proposal__c, Reviewer_Name__c, Reviewer_Type__c, Reviewer__r.Organisation__c, Reviewer__r.Organisation__r.Name, Status__c, Grant_Member_Status__c, Conflict_Reason__c
            FROM Reviewer_Mapping__c
            WHERE Proposal__c IN :proposalIds
            AND Reviewer_Type__c IN ('Ex-Grantee', 'Peer')
        ];

        Map<Id, List<Reviewer_Mapping__c>> reviewersByProposal = new Map<Id, List<Reviewer_Mapping__c>>();

        for (Reviewer_Mapping__c reviewer : reviewerMappings) {
            if (!reviewersByProposal.containsKey(reviewer.Proposal__c)) {
                reviewersByProposal.put(reviewer.Proposal__c, new List<Reviewer_Mapping__c>());
            }
            reviewersByProposal.get(reviewer.Proposal__c).add(reviewer);
        }

        List<ProposalRow> rows = new List<ProposalRow>();

        for (Proposal__c proposal : proposals) {

            String expectedReviewerType;

            if (proposal.Proposal_Status__c == 'Prelim Review') {
                expectedReviewerType = 'Ex-Grantee';
            }
            else {
                expectedReviewerType = 'Peer';
            }

            List<Reviewer_Mapping__c> proposalReviewers = reviewersByProposal.get(proposal.Id);

            List<ReviewerDetail> reviewerDetails = new List<ReviewerDetail>();
            Id applicantOrgId = applicantOrganizationIdByProposal.get(proposal.Id);

            if (proposalReviewers != null) {

                for (Reviewer_Mapping__c reviewer : proposalReviewers) {

                    if (reviewer.Reviewer_Type__c != expectedReviewerType) {
                        continue;
                    }

                    String decision = 'Pending';

                    if (reviewer.Grant_Member_Status__c == 'Approved') {
                        decision = 'Approved';
                    }
                    else if (reviewer.Grant_Member_Status__c == 'Conflict') {
                        decision = 'Conflict';
                    }

                    // Organization conflict: the reviewer's Organisation (Account) is
                    // the same Account as the applicant's - compared by Id, not Name.
                    Id reviewerOrgId = reviewer.Reviewer__r?.Organisation__c;
                    Boolean hasOrganizationConflict =
                        reviewerOrgId != null &&
                        applicantOrgId != null &&
                        reviewerOrgId == applicantOrgId;

                    reviewerDetails.add(
                        new ReviewerDetail(
                            reviewer.Id,
                            reviewer.Reviewer_Name__c,
                            reviewer.Reviewer__r?.Organisation__r?.Name != null ? reviewer.Reviewer__r.Organisation__r.Name : '',
                            decision,
                            reviewer.Conflict_Reason__c,
                            hasOrganizationConflict
                        )
                    );

                }

            }

            String schemeName = '';

            if (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null) {
                schemeName = proposal.Yearly_Scheme__r.Scheme_Items__r.Name;
            }

            rows.add(
                new ProposalRow(
                    proposal.Id,
                    proposal.Proposal_Id__c,
                    applicantByProposal.get(proposal.Id),
                    applicantOrganizationByProposal.get(proposal.Id),
                    schemeName,
                    proposal.Proposal_Status__c,
                    reviewerDetails
                )
            );

        }

        Integer totalPages = calculateTotalPages(totalRecords);

        return new ProposalPage(
            rows,
            totalRecords,
            totalPages,
            !isPrevious && String.isNotBlank(proposals[proposals.size() - 1].Id),
            String.isNotBlank(cursorId),
            String.valueOf(proposals[0].Id),
            String.valueOf(proposals[proposals.size() - 1].Id)
        );

    }

    // Single-proposal counterpart to getProposals - same reviewer-detail-building logic
    // (expected Reviewer_Type__c by Proposal_Status__c, organization-conflict detection),
    // but scoped to one Proposal instead of a paginated list. Powers the standalone
    // "Assign Reviewers" component embedded from myEligibilityChecks. Not cacheable - reused
    // imperatively right after saveReviewerDecision/addReviewersToProposal, and a cacheable
    // method here would risk serving the LDS client cache's stale pre-save response (the
    // same bug fixed on GrantTeamResponseItemsController.getGrantTeamResponseItems).
    @AuraEnabled
    public static ProposalRow getReviewerAssignmentsForProposal(Id proposalId) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }

        List<Proposal__c> proposals = [
            SELECT Id, Proposal_Id__c, Proposal_Status__c,
                   Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        if (proposals.isEmpty()) {
            throw new AuraHandledException('Proposal not found or you do not have access.');
        }
        Proposal__c proposal = proposals[0];

        String applicantName = '';
        String applicantOrganization = '';
        Id applicantOrgId;
        for (Applicant_Proposal_Association__c apa : [
            SELECT Contact__r.Name, Contact__r.AccountId, Contact__r.Account.Name
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND Is_Coordinator__c = true
            LIMIT 1
        ]) {
            applicantName = apa.Contact__r != null ? apa.Contact__r.Name : '';
            applicantOrganization = (apa.Contact__r != null && apa.Contact__r.Account != null)
                ? apa.Contact__r.Account.Name
                : '';
            applicantOrgId = apa.Contact__r != null ? apa.Contact__r.AccountId : null;
        }

        // Same business rule as getProposals: Prelim Review -> Ex-Grantee, Peer Review -> Peer
        String expectedReviewerType = proposal.Proposal_Status__c == 'Prelim Review' ? 'Ex-Grantee' : 'Peer';

        List<ReviewerDetail> reviewerDetails = new List<ReviewerDetail>();
        for (Reviewer_Mapping__c reviewer : [
            SELECT Id, Reviewer_Name__c, Reviewer__r.Organisation__c, Reviewer__r.Organisation__r.Name,
                   Grant_Member_Status__c, Conflict_Reason__c, Status__c, ReviewerResponse__c
            FROM Reviewer_Mapping__c
            WHERE Proposal__c = :proposalId
            AND Reviewer_Type__c = :expectedReviewerType
        ]) {
            String decision = 'Pending';
            if (reviewer.Grant_Member_Status__c == 'Approved') {
                decision = 'Approved';
            } else if (reviewer.Grant_Member_Status__c == 'Conflict') {
                decision = 'Conflict';
            }

            Id reviewerOrgId = reviewer.Reviewer__r?.Organisation__c;
            Boolean hasOrganizationConflict =
                reviewerOrgId != null &&
                applicantOrgId != null &&
                reviewerOrgId == applicantOrgId;

            ReviewerDetail detail = new ReviewerDetail(
                reviewer.Id,
                reviewer.Reviewer_Name__c,
                reviewer.Reviewer__r?.Organisation__r?.Name != null ? reviewer.Reviewer__r.Organisation__r.Name : '',
                decision,
                reviewer.Conflict_Reason__c,
                hasOrganizationConflict
            );
            detail.status = reviewer.Status__c;
            detail.reviewerResponse = reviewer.ReviewerResponse__c;
            reviewerDetails.add(detail);
        }

        String schemeName = (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null)
            ? proposal.Yearly_Scheme__r.Scheme_Items__r.Name
            : '';

        return new ProposalRow(
            proposal.Id,
            proposal.Proposal_Id__c,
            applicantName,
            applicantOrganization,
            schemeName,
            proposal.Proposal_Status__c,
            reviewerDetails
        );
    }

    /*
     * POPUP PAGINATION IS HANDLED HERE. PAGE SIZE = 20
     * Directions: FIRST, NEXT, PREV, LAST
     */
    @AuraEnabled(cacheable=true)
    public static ReviewerPage getAvailableReviewers(
        Id proposalId,
        String nameSearch,
        String emailSearch,
        String cursorId,
        String direction
    ) {

        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }

        Proposal__c proposal = [
            SELECT Id, Proposal_Status__c, Keywords__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];

        // Popup reviewer type: Prelim Review -> Ex-Grantee, Peer Review -> Peer

        String reviewerType;

        if (proposal.Proposal_Status__c == 'Prelim Review') {
            reviewerType = 'Ex-Grantee';
        }
        else if (proposal.Proposal_Status__c == 'Peer Review') {
            reviewerType = 'Peer';
        }
        else {
            throw new AuraHandledException('Reviewers cannot be added for this proposal status.');
        }

        // Existing mappings - prevent duplicate reviewer assignments

        Set<Id> existingReviewerIds = new Set<Id>();

        for (Reviewer_Mapping__c mapping : [
            SELECT Reviewer__c
            FROM Reviewer_Mapping__c
            WHERE Proposal__c = :proposalId
            AND Reviewer__c != null
        ]) {
            existingReviewerIds.add(mapping.Reviewer__c);
        }

        String namePattern;
        String emailPattern;

        if (String.isNotBlank(nameSearch)) {
            namePattern = '%' + String.escapeSingleQuotes(nameSearch.trim()) + '%';
        }

        if (String.isNotBlank(emailSearch)) {
            emailPattern = '%' + String.escapeSingleQuotes(emailSearch.trim()) + '%';
        }

        String whereClause = ' WHERE Reviewer_Type__c = :reviewerType ';

        // Existing reviewers should not appear

        if (!existingReviewerIds.isEmpty()) {
            whereClause += ' AND Id NOT IN :existingReviewerIds ';
        }

        // Name search: First Name OR Last Name

        if (String.isNotBlank(nameSearch)) {
            whereClause += ' AND (First_Name__c LIKE :namePattern ' +
                ' OR Last_Name__c LIKE :namePattern) ';
        }

        if (String.isNotBlank(emailSearch)) {
            whereClause += ' AND Email_Address__c LIKE :emailPattern ';
        }

        // One query for every candidate of this type (with their keywords), then keyword
        // matching and paging happen in memory - keyword substring matching can't be expressed in SOQL.
        String reviewerQuery =
            'SELECT ' +
                'Id, ' +
                'First_Name__c, ' +
                'Last_Name__c, ' +
                'Email_Address__c, ' +
                'Organisation__r.Name, ' +
                'Reviewer_Type__c, ' +
                '(SELECT Keyword_Name__c FROM Keywords__r) ' +
            'FROM Reviewer__c ' +
            whereClause +
            ' ORDER BY Id ASC';

        List<Reviewer__c> candidates = Database.query(reviewerQuery);

        // Name or email search overrides the keyword rule entirely. Without a search, reviewers
        // are matched by keyword; if the proposal has no keywords, every candidate is shown.
        Boolean isSearching = String.isNotBlank(nameSearch) || String.isNotBlank(emailSearch);
        List<String> proposalKeywords = parseKeywords(proposal.Keywords__c);
        String message;
        List<Reviewer__c> matched = new List<Reviewer__c>();

        if (isSearching) {
            matched = candidates;
        }
        else if (proposalKeywords.isEmpty()) {
            message = 'This proposal does not have any keywords, so all ' + reviewerType + ' reviewers are shown.';
            matched = candidates;
        }
        else {
            for (Reviewer__c reviewer : candidates) {
                if (reviewerMatchesKeywords(reviewer, proposalKeywords)) {
                    matched.add(reviewer);
                }
            }
        }

        String normalizedDirection = String.isBlank(direction) ? 'FIRST' : direction;
        Integer total = matched.size();
        Integer startIndex;
        Integer endIndex;

        if (normalizedDirection == 'FIRST') {
            startIndex = 0;
            endIndex = Math.min(PAGE_SIZE, total);
        }
        else if (normalizedDirection == 'NEXT') {
            Integer cursorIndex = indexOfReviewer(matched, cursorId);
            startIndex = cursorIndex < 0 ? 0 : cursorIndex + 1;
            endIndex = Math.min(startIndex + PAGE_SIZE, total);
        }
        else if (normalizedDirection == 'PREV') {
            Integer cursorIndex = indexOfReviewer(matched, cursorId);
            endIndex = cursorIndex < 0 ? total : cursorIndex + 1;
            startIndex = Math.max(0, endIndex - PAGE_SIZE);
        }
        else if (normalizedDirection == 'LAST') {
            startIndex = Math.max(0, total - PAGE_SIZE);
            endIndex = total;
        }
        else {
            throw new AuraHandledException('Invalid reviewer pagination direction.');
        }

        List<Reviewer__c> reviewers = new List<Reviewer__c>();
        for (Integer i = startIndex; i < endIndex; i++) {
            reviewers.add(matched[i]);
        }

        List<ReviewerRow> rows = new List<ReviewerRow>();

        for (Reviewer__c reviewer : reviewers) {

            String fullName = '';

            if (String.isNotBlank(reviewer.First_Name__c)) {
                fullName += reviewer.First_Name__c;
            }

            if (String.isNotBlank(reviewer.Last_Name__c)) {
                if (String.isNotBlank(fullName)) {
                    fullName += ' ';
                }
                fullName += reviewer.Last_Name__c;
            }

            rows.add(
                new ReviewerRow(
                    reviewer.Id,
                    fullName,
                    reviewer.Email_Address__c,
                    reviewer.Reviewer_Type__c,
                    reviewer.Organisation__r != null ? reviewer.Organisation__r.Name : ''
                )
            );

        }

        String firstCursor;
        String lastCursor;

        if (!reviewers.isEmpty()) {
            firstCursor = String.valueOf(reviewers[0].Id);
            lastCursor = String.valueOf(reviewers[reviewers.size() - 1].Id);
        }

        ReviewerPage page = new ReviewerPage(
            rows,
            total,
            calculateTotalPages(total),
            startIndex > 0,
            endIndex < total,
            firstCursor,
            lastCursor
        );
        page.message = message;
        return page;

    }

    private static List<String> parseKeywords(String keywordsText) {
        List<String> keywords = new List<String>();
        if (String.isBlank(keywordsText)) {
            return keywords;
        }
        for (String kw : keywordsText.split(',')) {
            String normalized = kw.trim().toLowerCase();
            if (String.isNotBlank(normalized)) {
                keywords.add(normalized);
            }
        }
        return keywords;
    }

    // Same rule as ProposalTriggerHandler auto-assignment: a reviewer matches when any of their
    // keywords is a case-insensitive substring of any of the proposal's keywords.
    private static Boolean reviewerMatchesKeywords(Reviewer__c reviewer, List<String> proposalKeywords) {
        for (Keywords__c keyword : reviewer.Keywords__r) {
            if (String.isBlank(keyword.Keyword_Name__c)) {
                continue;
            }
            String reviewerKeyword = keyword.Keyword_Name__c.toLowerCase();
            for (String proposalKeyword : proposalKeywords) {
                if (proposalKeyword.contains(reviewerKeyword)) {
                    return true;
                }
            }
        }
        return false;
    }

    private static Integer indexOfReviewer(List<Reviewer__c> reviewers, String reviewerId) {
        if (String.isBlank(reviewerId)) {
            return -1;
        }
        for (Integer i = 0; i < reviewers.size(); i++) {
            if (String.valueOf(reviewers[i].Id) == reviewerId) {
                return i;
            }
        }
        return -1;
    }

    @AuraEnabled
    public static void addReviewersToProposal(
        Id proposalId,
        List<Id> reviewerIds
    ) {

        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }

        if (reviewerIds == null || reviewerIds.isEmpty()) {
            throw new AuraHandledException('Please select at least one reviewer.');
        }

        Proposal__c proposal = [
            SELECT Id, Proposal_Status__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];

        // Popup business rule: Prelim Review -> Ex-Grantee, Peer Review -> Peer

        String reviewerType;
        // Application_Stages__c on the Reviewer_Mapping__c being inserted - same 'Prelims'/'Full'
        // values ProposalTriggerHandler's auto-assign path uses, so these manually-added mappings
        // show up in Reviewer Response components the same way the auto-assigned ones do.
        String applicationStage;

        if (proposal.Proposal_Status__c == 'Prelim Review') {
            reviewerType = 'Ex-Grantee';
            applicationStage = 'Prelims';
        }
        else if (proposal.Proposal_Status__c == 'Peer Review') {
            reviewerType = 'Peer';
            applicationStage = 'Full';
        }
        else {
            throw new AuraHandledException('Reviewers cannot be added for this proposal status.');
        }

        Set<Id> existingReviewerIds = new Set<Id>();

        for (Reviewer_Mapping__c mapping : [
            SELECT Reviewer__c
            FROM Reviewer_Mapping__c
            WHERE Proposal__c = :proposalId
            AND Reviewer__c IN :reviewerIds
        ]) {
            if (mapping.Reviewer__c != null) {
                existingReviewerIds.add(mapping.Reviewer__c);
            }
        }

        List<Reviewer__c> selectedReviewers = [
            SELECT Id, First_Name__c, Last_Name__c, Email_Address__c, Reviewer_Type__c
            FROM Reviewer__c
            WHERE Id IN :reviewerIds
        ];

        if (selectedReviewers.isEmpty()) {
            throw new AuraHandledException('Selected reviewers were not found.');
        }

        List<Reviewer_Mapping__c> mappingsToInsert = new List<Reviewer_Mapping__c>();

        for (Reviewer__c reviewer : selectedReviewers) {

            // Prevent duplicate

            if (existingReviewerIds.contains(reviewer.Id)) {
                continue;
            }

            // Validate reviewer type

            if (reviewer.Reviewer_Type__c != reviewerType) {
                throw new AuraHandledException(
                    'Reviewer ' + reviewer.First_Name__c + ' ' + reviewer.Last_Name__c +
                    ' is not valid for this proposal status.'
                );
            }

            mappingsToInsert.add(
                new Reviewer_Mapping__c(
                    Proposal__c = proposalId,
                    Reviewer__c = reviewer.Id,
                    Application_Stages__c = applicationStage
                )
            );

        }

        if (mappingsToInsert.isEmpty()) {
            throw new AuraHandledException('All selected reviewers are already assigned to this proposal.');
        }

        insert mappingsToInsert;

    }

    @AuraEnabled
    public static void updateReviewerDecision(
        Id reviewerMappingId,
        String decision,
        String conflictReason
    ) {

        if (reviewerMappingId == null) {
            throw new AuraHandledException('Reviewer Mapping Id is required.');
        }

        if (decision != 'Pending' && decision != 'Approved' && decision != 'Conflict') {
            throw new AuraHandledException('Invalid reviewer decision.');
        }

        // Conflict requires reason

        if (decision == 'Conflict') {

            if (String.isBlank(conflictReason)) {
                throw new AuraHandledException('Please enter a conflict reason.');
            }

            if (conflictReason.length() > 255) {
                throw new AuraHandledException('Conflict reason cannot exceed 255 characters.');
            }

        }

        // Grant_Member_Status__c records the Grants Team's own approve/conflict decision about
        // this reviewer - distinct from Status__c, which tracks the reviewer's own review
        // progress (Assigned/Submitted/COI Submitted). This decision also resets Status__c to
        // reflect it (process change), but only while the reviewer hasn't already submitted -
        // once Status__c is 'Submitted' it's left untouched, so a Grants Team decision made
        // after the fact can't undo a real submission and desync
        // ReviewerMappingTriggerHandler.updateReviewerEligibilityStatus's submitted count.
        Reviewer_Mapping__c reviewer = [
            SELECT Id, Grant_Member_Status__c, Conflict_Reason__c, Status__c
            FROM Reviewer_Mapping__c
            WHERE Id = :reviewerMappingId
            LIMIT 1
        ];

        Boolean alreadySubmitted = reviewer.Status__c == 'Submitted';

        if (decision == 'Approved') {
            reviewer.Grant_Member_Status__c = 'Approved';
            if (!alreadySubmitted) {
                reviewer.Status__c = 'Assigned';
            }
            reviewer.Conflict_Reason__c = null;
        }
        else if (decision == 'Conflict') {
            reviewer.Grant_Member_Status__c = 'Conflict';
            if (!alreadySubmitted) {
                reviewer.Status__c = 'Pending';
            }
            reviewer.Conflict_Reason__c = conflictReason;
        }
        else {
            reviewer.Grant_Member_Status__c = 'Pending';
            if (!alreadySubmitted) {
                reviewer.Status__c = 'Pending';
            }
            reviewer.Conflict_Reason__c = null;
        }

        update reviewer;

    }

    private static Integer calculateTotalPages(Integer totalRecords) {

        if (totalRecords == 0) {
            return 0;
        }

        return (Integer) Math.ceil(
            Decimal.valueOf(totalRecords) / Decimal.valueOf(PAGE_SIZE)
        );

    }

    public class ReviewerDetail {

        @AuraEnabled public Id reviewerMappingId;
        @AuraEnabled public String reviewerName;
        @AuraEnabled public String organizationName;
        @AuraEnabled public String decision;
        @AuraEnabled public String conflictReason;
        @AuraEnabled public Boolean hasOrganizationConflict;
        @AuraEnabled public String status;
        @AuraEnabled public String reviewerResponse;

        public ReviewerDetail(
            Id reviewerMappingId,
            String reviewerName,
            String organizationName,
            String decision,
            String conflictReason,
            Boolean hasOrganizationConflict
        ) {
            this.reviewerMappingId = reviewerMappingId;
            this.reviewerName = reviewerName;
            this.organizationName = organizationName;
            this.decision = decision;
            this.conflictReason = conflictReason;
            this.hasOrganizationConflict = hasOrganizationConflict;
        }

    }

    public class ProposalRow {

        @AuraEnabled public Id proposalId;
        @AuraEnabled public String applicationId;
        @AuraEnabled public String applicantName;
        @AuraEnabled public String schemeName;
        @AuraEnabled public String proposalStatus;
        @AuraEnabled public List<ReviewerDetail> reviewerDetails;
        @AuraEnabled public String applicantOrganization;

        public ProposalRow(
            Id proposalId,
            String applicationId,
            String applicantName,
            String applicantOrganization,
            String schemeName,
            String proposalStatus,
            List<ReviewerDetail> reviewerDetails
        ) {
            this.proposalId = proposalId;
            this.applicationId = applicationId;
            this.applicantName = applicantName;
            this.applicantOrganization = applicantOrganization;
            this.schemeName = schemeName;
            this.proposalStatus = proposalStatus;
            this.reviewerDetails = reviewerDetails;
        }

    }

    public class ProposalPage {

        @AuraEnabled public List<ProposalRow> records;
        @AuraEnabled public Integer totalRecords;
        @AuraEnabled public Integer totalPages;
        @AuraEnabled public Boolean hasNext;
        @AuraEnabled public Boolean hasPrevious;
        @AuraEnabled public String firstCursor;
        @AuraEnabled public String lastCursor;

        public ProposalPage(
            List<ProposalRow> records,
            Integer totalRecords,
            Integer totalPages,
            Boolean hasNext,
            Boolean hasPrevious,
            String firstCursor,
            String lastCursor
        ) {
            this.records = records;
            this.totalRecords = totalRecords;
            this.totalPages = totalPages;
            this.hasNext = hasNext;
            this.hasPrevious = hasPrevious;
            this.firstCursor = firstCursor;
            this.lastCursor = lastCursor;
        }

    }

    public class ReviewerRow {

        @AuraEnabled public Id reviewerId;
        @AuraEnabled public String name;
        @AuraEnabled public String email;
        @AuraEnabled public String grantType;
        @AuraEnabled public String organizationName;

        public ReviewerRow(
            Id reviewerId,
            String name,
            String email,
            String grantType,
            String organizationName
        ) {
            this.reviewerId = reviewerId;
            this.name = name;
            this.email = email;
            this.grantType = grantType;
            this.organizationName = organizationName;
        }

    }

    public class ReviewerPage {

        @AuraEnabled public List<ReviewerRow> records;
        @AuraEnabled public Integer totalRecords;
        @AuraEnabled public Integer totalPages;
        @AuraEnabled public Boolean hasPrevious;
        @AuraEnabled public Boolean hasNext;
        @AuraEnabled public String firstCursor;
        @AuraEnabled public String lastCursor;
        @AuraEnabled public String message;

        public ReviewerPage(
            List<ReviewerRow> records,
            Integer totalRecords,
            Integer totalPages,
            Boolean hasPrevious,
            Boolean hasNext,
            String firstCursor,
            String lastCursor
        ) {
            this.records = records;
            this.totalRecords = totalRecords;
            this.totalPages = totalPages;
            this.hasPrevious = hasPrevious;
            this.hasNext = hasNext;
            this.firstCursor = firstCursor;
            this.lastCursor = lastCursor;
        }

    }

}