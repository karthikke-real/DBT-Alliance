// Returns every Outcomes__c record for a given Proposal (filtered on Outcomes__c.Proposal__c,
// per explicit instruction - not Link_To_Grant__c, a separate newer lookup to Proposal__c on
// the same object). Each record's category-specific fields are nested under the one details
// wrapper matching its own Type__c (Outcome Category) - the other 5 details wrappers stay null,
// rather than exposing all ~40 category fields flatly on every record regardless of its type.
@RestResource(urlMapping='/GetOutcomesByProposal/*')
global without sharing class GetOutcomesByProposalAPI {

    private static final String CATEGORY_PUBLICATIONS = 'Publications';
    private static final String CATEGORY_PATENTS = 'Patents';
    private static final String CATEGORY_MEDIA_ARTICLES = 'Media Articles';
    private static final String CATEGORY_CONTRIBUTION_TO_POLICY = 'Contribution to Policy';
    private static final String CATEGORY_CAPACITY_BUILDING = 'Capacity Building';
    private static final String CATEGORY_NEW_COLLABORATIONS = 'New Collaborations';

    @HttpGet
    global static OutcomesByProposalResponseWrapper getOutcomes() {
        OutcomesByProposalResponseWrapper response = new OutcomesByProposalResponseWrapper();
        response.outcomes = new List<OutcomeWrapper>();

        try {
            RestRequest req = RestContext.request;
            String proposalId = req.params.get('proposalId');

            if (String.isBlank(proposalId)) {
                response.success = false;
                response.message = 'proposalId is required.';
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

            List<Outcomes__c> outcomeRecords = [
                SELECT Id, Name, Type__c, Proposal__c, Link_To_Grant__c, CreatedDate,
                       // Publication Details
                       Title_of_the_Paper__c, Authors__c, Journal_Source_Name__c,
                       Publication_Year__c, Volume_Issue_Page_Number__c, DOI__c, Peer_Reviewed__c,
                       Authorship_Position__c, Publication_Type__c, Funding__c,
                       IA_Grant_Reference_Mentioned__c, Grant_Tagged_on_EuroPMC__c,
                       // Patent Details
                       Patent_Title__c, Publication_Outlet_Name__c, Filing_Date__c,
                       Patent_Status__c, Patent_Grant_Date__c, Acknowledges_Funding__c,
                       Abstract_Description__c,
                       // Media Articles Details
                       Article_Title__c, Publication_Date__c, Media_Type__c, URL_Link__c,
                       Mentions_Awardee_Name__c, Mentions_IA_Funding__c,
                       // Contribution to Policy Details
                       Contribution_Title__c, Contribution_Type__c, Meeting_Publication_Date__c,
                       Meeting_Location__c, Target_Audience__c, Policy_Area_Topic__c,
                       Publisher_Issuing_Body__c,
                       // Capacity Building Details
                       Activity_Title__c, Activity_Type__c, Role__c, From__c, To__c,
                       Number_of_People_Trained__c,
                       // New Collaborations Details
                       New_Collaborator_Name__c, Collaboration_Type__c,
                       Collaborator_Organisation__c, Contribution_of_Collaborator__c
                FROM Outcomes__c
                WHERE Proposal__c = :resolvedProposalId
                ORDER BY CreatedDate DESC
            ];

            // Outcome_Items__c (the per-trainee rows for a Capacity Building activity) is
            // queried in one bulk pass for every Capacity Building Outcome in this batch, not
            // per-record in the loop below.
            Set<Id> capacityBuildingOutcomeIds = new Set<Id>();
            for (Outcomes__c outcome : outcomeRecords) {
                if (CATEGORY_CAPACITY_BUILDING.equalsIgnoreCase(outcome.Type__c)) {
                    capacityBuildingOutcomeIds.add(outcome.Id);
                }
            }

            Map<Id, List<Outcome_Items__c>> itemsByOutcomeId = new Map<Id, List<Outcome_Items__c>>();
            if (!capacityBuildingOutcomeIds.isEmpty()) {
                for (Outcome_Items__c item : [
                    SELECT Id, Outcomes__c, Sr_No__c, Full_Name__c, Institution_Organisation__c,
                           Training_Date_From__c, Training_Date_To__c, Duration_Days__c,
                           Completion_Status__c, Type__c
                    FROM Outcome_Items__c
                    WHERE Outcomes__c IN :capacityBuildingOutcomeIds
                    ORDER BY Sr_No__c ASC NULLS LAST
                ]) {
                    if (!itemsByOutcomeId.containsKey(item.Outcomes__c)) {
                        itemsByOutcomeId.put(item.Outcomes__c, new List<Outcome_Items__c>());
                    }
                    itemsByOutcomeId.get(item.Outcomes__c).add(item);
                }
            }

            for (Outcomes__c outcome : outcomeRecords) {
                OutcomeWrapper wrapper = new OutcomeWrapper();
                wrapper.outcomeId = outcome.Id;
                wrapper.outcomeName = outcome.Name;
                wrapper.outcomeCategory = outcome.Type__c;
                wrapper.proposalId = outcome.Proposal__c;
                wrapper.linkToGrantId = outcome.Link_To_Grant__c;
                wrapper.createdDate = outcome.CreatedDate != null
                    ? outcome.CreatedDate.formatGmt('yyyy-MM-dd\'T\'HH:mm:ss.SSS\'Z\'')
                    : null;

                if (CATEGORY_PUBLICATIONS.equalsIgnoreCase(outcome.Type__c)) {
                    wrapper.publicationDetails = new PublicationDetailsWrapper(outcome);
                } else if (CATEGORY_PATENTS.equalsIgnoreCase(outcome.Type__c)) {
                    wrapper.patentDetails = new PatentDetailsWrapper(outcome);
                } else if (CATEGORY_MEDIA_ARTICLES.equalsIgnoreCase(outcome.Type__c)) {
                    wrapper.mediaArticlesDetails = new MediaArticlesDetailsWrapper(outcome);
                } else if (CATEGORY_CONTRIBUTION_TO_POLICY.equalsIgnoreCase(outcome.Type__c)) {
                    wrapper.contributionToPolicyDetails = new ContributionToPolicyDetailsWrapper(outcome);
                } else if (CATEGORY_CAPACITY_BUILDING.equalsIgnoreCase(outcome.Type__c)) {
                    CapacityBuildingDetailsWrapper capacityBuildingDetails = new CapacityBuildingDetailsWrapper(outcome);
                    List<Outcome_Items__c> matchingItems = itemsByOutcomeId.get(outcome.Id);
                    if (matchingItems != null) {
                        for (Outcome_Items__c item : matchingItems) {
                            capacityBuildingDetails.outcomeItems.add(new OutcomeItemWrapper(item));
                        }
                    }
                    wrapper.capacityBuildingDetails = capacityBuildingDetails;
                } else if (CATEGORY_NEW_COLLABORATIONS.equalsIgnoreCase(outcome.Type__c)) {
                    wrapper.newCollaborationsDetails = new NewCollaborationsDetailsWrapper(outcome);
                }
                // An Outcome with a blank/unrecognized Type__c simply gets no details wrapper
                // populated - outcomeId/outcomeCategory/proposalId/createdDate are still returned.

                response.outcomes.add(wrapper);
            }

            response.totalRecords = response.outcomes.size();
            response.success = true;
            response.message = 'Outcomes retrieved successfully.';
        } catch (Exception ex) {
            response.success = false;
            response.message = 'Error retrieving outcomes: ' + ex.getMessage();
        }

        return response;
    }

    global class OutcomesByProposalResponseWrapper {
        global Boolean success;
        global String message;
        global Integer totalRecords;
        global List<OutcomeWrapper> outcomes;
    }

    global class OutcomeWrapper {
        global Id outcomeId;                   // Outcomes__c record Id
        global String outcomeName;             // Outcomes__c.Name
        global String outcomeCategory;         // Type__c
        global Id proposalId;                  // Proposal__c
        global Id linkToGrantId;               // Link_To_Grant__c
        global String createdDate;

        // Only the one matching this record's outcomeCategory is populated; the rest stay null.
        global PublicationDetailsWrapper publicationDetails;
        global PatentDetailsWrapper patentDetails;
        global MediaArticlesDetailsWrapper mediaArticlesDetails;
        global ContributionToPolicyDetailsWrapper contributionToPolicyDetails;
        global CapacityBuildingDetailsWrapper capacityBuildingDetails;
        global NewCollaborationsDetailsWrapper newCollaborationsDetails;
    }

    global class PublicationDetailsWrapper {
        global String titleOfThePaper;
        global String authors;
        global String journalSourceName;
        global Decimal publicationYear;
        global String volumeIssuePageNumber;
        global String doi;
        global String peerReviewed;
        global String authorshipPosition;
        global String publicationType;
        global String funding;
        global String iaGrantReferenceMentioned;
        global String grantTaggedOnEuroPMC;

        public PublicationDetailsWrapper(Outcomes__c outcome) {
            this.titleOfThePaper = outcome.Title_of_the_Paper__c;
            this.authors = outcome.Authors__c;
            this.journalSourceName = outcome.Journal_Source_Name__c;
            this.publicationYear = outcome.Publication_Year__c;
            this.volumeIssuePageNumber = outcome.Volume_Issue_Page_Number__c;
            this.doi = outcome.DOI__c;
            this.peerReviewed = outcome.Peer_Reviewed__c;
            this.authorshipPosition = outcome.Authorship_Position__c;
            this.publicationType = outcome.Publication_Type__c;
            this.funding = outcome.Funding__c;
            this.iaGrantReferenceMentioned = outcome.IA_Grant_Reference_Mentioned__c;
            this.grantTaggedOnEuroPMC = outcome.Grant_Tagged_on_EuroPMC__c;
        }
    }

    global class PatentDetailsWrapper {
        global String patentTitle;
        global String publicationOutletName;
        global Date filingDate;
        global String patentStatus;
        global Date patentGrantDate;
        global String acknowledgesFunding;
        global String abstractDescription;

        public PatentDetailsWrapper(Outcomes__c outcome) {
            this.patentTitle = outcome.Patent_Title__c;
            this.publicationOutletName = outcome.Publication_Outlet_Name__c;
            this.filingDate = outcome.Filing_Date__c;
            this.patentStatus = outcome.Patent_Status__c;
            this.patentGrantDate = outcome.Patent_Grant_Date__c;
            this.acknowledgesFunding = outcome.Acknowledges_Funding__c;
            this.abstractDescription = outcome.Abstract_Description__c;
        }
    }

    global class MediaArticlesDetailsWrapper {
        global String articleTitle;
        global String publicationOutletName;
        global Date publicationDate;
        global String mediaType;
        global String urlLink;
        global String mentionsAwardeeName;
        global String mentionsIAFunding;

        public MediaArticlesDetailsWrapper(Outcomes__c outcome) {
            this.articleTitle = outcome.Article_Title__c;
            this.publicationOutletName = outcome.Publication_Outlet_Name__c;
            this.publicationDate = outcome.Publication_Date__c;
            this.mediaType = outcome.Media_Type__c;
            this.urlLink = outcome.URL_Link__c;
            this.mentionsAwardeeName = outcome.Mentions_Awardee_Name__c;
            this.mentionsIAFunding = outcome.Mentions_IA_Funding__c;
        }
    }

    global class ContributionToPolicyDetailsWrapper {
        global String title;
        global String type;
        global String authors;
        global Date meetingPublicationDate;
        global String meetingLocation;
        global String targetAudience;
        global String policyAreaTopic;
        global String urlLink;
        global String publisherIssuingBody;

        public ContributionToPolicyDetailsWrapper(Outcomes__c outcome) {
            this.title = outcome.Contribution_Title__c;
            this.type = outcome.Contribution_Type__c;
            this.authors = outcome.Authors__c;
            this.meetingPublicationDate = outcome.Meeting_Publication_Date__c;
            this.meetingLocation = outcome.Meeting_Location__c;
            this.targetAudience = outcome.Target_Audience__c;
            this.policyAreaTopic = outcome.Policy_Area_Topic__c;
            this.urlLink = outcome.URL_Link__c;
            this.publisherIssuingBody = outcome.Publisher_Issuing_Body__c;
        }
    }

    global class CapacityBuildingDetailsWrapper {
        global String activityTitle;
        global String activityType;
        global String role;
        global Date fromDate;
        global Date toDate;
        global Decimal numberOfPeopleTrained;
        global List<OutcomeItemWrapper> outcomeItems;

        public CapacityBuildingDetailsWrapper(Outcomes__c outcome) {
            this.activityTitle = outcome.Activity_Title__c;
            this.activityType = outcome.Activity_Type__c;
            this.role = outcome.Role__c;
            this.fromDate = outcome.From__c;
            this.toDate = outcome.To__c;
            this.numberOfPeopleTrained = outcome.Number_of_People_Trained__c;
            this.outcomeItems = new List<OutcomeItemWrapper>();
        }
    }

    // Outcome_Items__c - the per-trainee rows under a Capacity Building Outcome.
    global class OutcomeItemWrapper {
        global Id outcomeItemId;
        global Decimal srNo;
        global String fullName;
        global String institutionOrganisation;
        global Date trainingDateFrom;
        global Date trainingDateTo;
        global Decimal durationDays;
        global String completionStatus;
        global String type;

        public OutcomeItemWrapper(Outcome_Items__c item) {
            this.outcomeItemId = item.Id;
            this.srNo = item.Sr_No__c;
            this.fullName = item.Full_Name__c;
            this.institutionOrganisation = item.Institution_Organisation__c;
            this.trainingDateFrom = item.Training_Date_From__c;
            this.trainingDateTo = item.Training_Date_To__c;
            this.durationDays = item.Duration_Days__c;
            this.completionStatus = item.Completion_Status__c;
            this.type = item.Type__c;
        }
    }

    global class NewCollaborationsDetailsWrapper {
        global String newCollaboratorName;
        global String collaborationType;
        global String collaboratorOrganisation;
        global String contributionOfCollaborator;

        public NewCollaborationsDetailsWrapper(Outcomes__c outcome) {
            this.newCollaboratorName = outcome.New_Collaborator_Name__c;
            this.collaborationType = outcome.Collaboration_Type__c;
            this.collaboratorOrganisation = outcome.Collaborator_Organisation__c;
            this.contributionOfCollaborator = outcome.Contribution_of_Collaborator__c;
        }
    }
}