/**
 * Backend for the Collaborative Grants (CDG / CCG / MCG) read-only application
 * form (collaborativeApplicationForm LWC), opened from the Collaborative
 * Applications dashboard. Kept separate from ProposalApplicantDetailsController
 * so Fellowship behaviour is never affected. One method per form section is
 * added here as each section is built; only Project Summary exists so far.
 */
public with sharing class CollaborativeApplicationFormController {

    private static final Set<String> COLLABORATIVE_GRANTS_RECORD_TYPES = new Set<String>{
        'Career_Development_Grants_CDG',
        'Catalytic_Collaborative_Grants_CCG',
        'Multi_institutional_Collaborative_Grants_MCG'
    };

    public class ProjectSummaryWrapper {
        @AuraEnabled public Id proposalId;
        @AuraEnabled public String proposalName;
        @AuraEnabled public String proposalIdDisplay;
        @AuraEnabled public String schemeItemName;
        @AuraEnabled public String recordTypeDeveloperName;
        @AuraEnabled public String proposalStatus;
        @AuraEnabled public String applicationStage;
        @AuraEnabled public String projectTitle;
        @AuraEnabled public String researchSummary;
        @AuraEnabled public String nonSpecialistSummary;
        @AuraEnabled public List<String> keywords = new List<String>();
    }

    public class AttachmentWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String name;
        @AuraEnabled public String url;
    }

    public class ResearchProposalWrapper {
        @AuraEnabled public String background;
        @AuraEnabled public String aims;
        @AuraEnabled public String researchPlan;
        @AuraEnabled public String innovation;
        @AuraEnabled public String references;
        @AuraEnabled public String aiToolsUsed;
        @AuraEnabled public List<AttachmentWrapper> schematic = new List<AttachmentWrapper>();
        @AuraEnabled public List<AttachmentWrapper> proofOfConcept = new List<AttachmentWrapper>();
        @AuraEnabled public List<AttachmentWrapper> figures = new List<AttachmentWrapper>();
    }

    // S3 folders the applicant portal uploads each Research Proposal attachment into.
    // Older schematic uploads went to /flowcharts/.
    private static final String SCHEMATIC_FOLDER = '/mcg-research-schematic/';
    private static final String LEGACY_SCHEMATIC_FOLDER = '/flowcharts/';
    private static final String PROOF_FOLDER = '/mcg-research-proof/';
    private static final String FIGURES_FOLDER = '/mcg-research-figures/';

    private static void assertCollaborativeProposal(Id proposalId) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }
        List<Proposal__c> proposals = [
            SELECT Id, RecordType.DeveloperName
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        if (proposals.isEmpty()) {
            throw new AuraHandledException('Proposal not found or you do not have access.');
        }
        String recordTypeName = proposals[0].RecordType != null ? proposals[0].RecordType.DeveloperName : null;
        if (!COLLABORATIVE_GRANTS_RECORD_TYPES.contains(recordTypeName)) {
            throw new AuraHandledException('This proposal is not a Collaborative Grants application.');
        }
    }

    // Applicant uploads store the requirement title (e.g. "MCG Research: Proof of concept" /
    // "CCG Research: Schematic overview")
    // or a UDOC-n auto-number as the name; show the original file name from the URL instead.
    @TestVisible
    private static String attachmentDisplayName(String savedName, String url) {
        if (String.isNotBlank(savedName)
            && !savedName.startsWith('MCG Research:')
            && !savedName.startsWith('CCG Research:')
            && !savedName.startsWith('CDG Research:')
            && !Pattern.matches('(?i)^UDOC-\\d+$', savedName)) {
            return savedName;
        }
        if (String.isNotBlank(url)) {
            String path = url.substringBefore('?');
            String fileName = path.substringAfterLast('/');
            if (String.isNotBlank(fileName)) {
                try {
                    fileName = EncodingUtil.urlDecode(fileName, 'UTF-8');
                } catch (Exception e) {
                    // Keep the raw name when it is not valid percent-encoding.
                }
                fileName = fileName.replaceFirst('(?i)^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}_', '');
                if (String.isNotBlank(fileName)) {
                    return fileName;
                }
            }
        }
        return 'Uploaded document';
    }

    // Not cacheable, same reasoning as getProjectSummary.
    @AuraEnabled
    public static ResearchProposalWrapper getResearchProposal(Id proposalId) {
        assertCollaborativeProposal(proposalId);

        Proposal__c proposal = [
            SELECT Id,
                   Background_And_Rationale__c,
                   Aims_and_Hypotheses__c,
                   Research_Plan__c,
                   Innovation__c,
                   References__c,
                   AI_tools_used__c,
                   (SELECT Id, User_Document_Name__c, Document_Link__c
                    FROM User_Documents__r
                    WHERE Stages__c = 'Full'
                    ORDER BY CreatedDate ASC)
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];

        ResearchProposalWrapper wrapper = new ResearchProposalWrapper();
        wrapper.background = proposal.Background_And_Rationale__c;
        wrapper.aims = proposal.Aims_and_Hypotheses__c;
        wrapper.researchPlan = proposal.Research_Plan__c;
        wrapper.innovation = proposal.Innovation__c;
        wrapper.references = proposal.References__c;
        wrapper.aiToolsUsed = proposal.AI_tools_used__c;

        for (User_Documents__c doc : proposal.User_Documents__r) {
            String url = doc.Document_Link__c;
            // Document_Link__c is long text, so it cannot be filtered in SOQL.
            if (String.isBlank(url)) {
                continue;
            }
            AttachmentWrapper attachment = new AttachmentWrapper();
            attachment.recordId = doc.Id;
            attachment.url = url;
            attachment.name = attachmentDisplayName(doc.User_Document_Name__c, url);
            if (url.contains(SCHEMATIC_FOLDER) || url.contains(LEGACY_SCHEMATIC_FOLDER)) {
                wrapper.schematic.add(attachment);
            } else if (url.contains(PROOF_FOLDER)) {
                wrapper.proofOfConcept.add(attachment);
            } else if (url.contains(FIGURES_FOLDER)) {
                wrapper.figures.add(attachment);
            }
        }
        return wrapper;
    }

    // Not cacheable: the proposal is edited by applicants in the portal while
    // staff have this form open, and a stale cached read would hide that.
    @AuraEnabled
    public static ProjectSummaryWrapper getProjectSummary(Id proposalId) {
        if (proposalId == null) {
            throw new AuraHandledException('Proposal Id is required.');
        }

        List<Proposal__c> proposals = [
            SELECT Id,
                   Name,
                   Proposal_Id__c,
                   Proposal_Status__c,
                   Application_Stages__c,
                   Project_Title__c,
                   Proposed_Research_highlighting_Elements__c,
                   Summary_of_Non_Specialist_Audience__c,
                   Keywords__c,
                   RecordType.DeveloperName,
                   Yearly_Scheme__r.Scheme_Items__r.Name
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        if (proposals.isEmpty()) {
            throw new AuraHandledException('Proposal not found or you do not have access.');
        }

        Proposal__c proposal = proposals[0];
        String recordTypeName = proposal.RecordType != null ? proposal.RecordType.DeveloperName : null;
        if (!COLLABORATIVE_GRANTS_RECORD_TYPES.contains(recordTypeName)) {
            throw new AuraHandledException('This proposal is not a Collaborative Grants application.');
        }

        ProjectSummaryWrapper wrapper = new ProjectSummaryWrapper();
        wrapper.proposalId = proposal.Id;
        wrapper.proposalName = proposal.Name;
        wrapper.proposalIdDisplay = String.isNotBlank(proposal.Proposal_Id__c) ? proposal.Proposal_Id__c : proposal.Name;
        wrapper.recordTypeDeveloperName = recordTypeName;
        wrapper.proposalStatus = proposal.Proposal_Status__c;
        wrapper.applicationStage = proposal.Application_Stages__c;
        wrapper.projectTitle = proposal.Project_Title__c;
        wrapper.researchSummary = proposal.Proposed_Research_highlighting_Elements__c;
        wrapper.nonSpecialistSummary = proposal.Summary_of_Non_Specialist_Audience__c;
        if (proposal.Yearly_Scheme__r != null && proposal.Yearly_Scheme__r.Scheme_Items__r != null) {
            wrapper.schemeItemName = proposal.Yearly_Scheme__r.Scheme_Items__r.Name;
        }
        if (String.isNotBlank(proposal.Keywords__c)) {
            for (String keyword : proposal.Keywords__c.split(',')) {
                if (String.isNotBlank(keyword)) {
                    wrapper.keywords.add(keyword.trim());
                }
            }
        }
        return wrapper;
    }

    /* ================================================================
       10. DATA MANAGEMENT / 11. DISSEMINATION PLANS / 12. GOVERNANCE AND OVERSIGHT
       ================================================================ */

    private static final String COORDINATOR_ROLE = 'Programme Coordinator';
    private static final String RAC_ROLE = 'Research Advisory Committee';

    @AuraEnabled
    public static String getDataManagementPlan(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        return [SELECT Data_Management_Plan__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1].Data_Management_Plan__c;
    }

    public class DisseminationWrapper {
        @AuraEnabled public String intellectualProperty;
        @AuraEnabled public String policyEngagement;
        @AuraEnabled public String conferences;
        @AuraEnabled public String knowledgeToSociety;
    }

    @AuraEnabled
    public static DisseminationWrapper getDisseminationPlans(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        Proposal__c proposal = [
            SELECT Intellectual_Property_Commercial__c,
                   Policy_Practice_Engagement__c,
                   Conferences_Academic_Presentations__c,
                   Dissemination_Knowledge_Society__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        DisseminationWrapper wrapper = new DisseminationWrapper();
        wrapper.intellectualProperty = proposal.Intellectual_Property_Commercial__c;
        wrapper.policyEngagement = proposal.Policy_Practice_Engagement__c;
        wrapper.conferences = proposal.Conferences_Academic_Presentations__c;
        wrapper.knowledgeToSociety = proposal.Dissemination_Knowledge_Society__c;
        return wrapper;
    }

    public class GovernanceContactWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String role; // Programme Coordinator | Research Advisory Committee
        @AuraEnabled public String title;
        @AuraEnabled public String firstName;
        @AuraEnabled public String lastName;
        @AuraEnabled public String currentPosition;
        @AuraEnabled public String organisation;
        @AuraEnabled public String email;
        @AuraEnabled public String nationality;
        @AuraEnabled public String gender;
        @AuraEnabled public String department;
        @AuraEnabled public String cityTown;
        @AuraEnabled public String district;
        @AuraEnabled public String state;
        @AuraEnabled public String pincode;
        @AuraEnabled public String telephone;
        @AuraEnabled public String expertise;
        @AuraEnabled public Decimal yearsExperience;
        @AuraEnabled public Boolean notified;
        @AuraEnabled public Boolean emailSent;
        // Collaborators only
        @AuraEnabled public String extentOfCollaboration;
        @AuraEnabled public String mtaRequired;
        // Document_Link__c of the collaborator's User Document (latest) - the View button
        @AuraEnabled public String documentUrl;
    }

    private static GovernanceContactWrapper mapParticipant(Additional_Partcipant__c row) {
        GovernanceContactWrapper contact = new GovernanceContactWrapper();
        contact.recordId = row.Id;
        contact.role = row.Roles__c;
        contact.title = row.Title__c;
        contact.firstName = row.First_Name__c;
        contact.lastName = row.Last_Name__c;
        contact.currentPosition = row.Designation__c;
        contact.organisation = row.Organisation__c;
        contact.email = row.Email__c;
        contact.nationality = row.Nationality__c;
        contact.gender = row.Gender__c;
        contact.department = row.Department__c;
        contact.cityTown = row.City_Town__c;
        contact.district = row.District__c;
        contact.state = row.State__c;
        contact.pincode = row.Pincode__c == null ? null : String.valueOf(row.Pincode__c.longValue());
        contact.telephone = row.Telephone__c;
        contact.expertise = row.Expertise__c;
        contact.yearsExperience = row.Years_of_experience_as_independent_PI__c;
        contact.notified = row.Notify_through_Email__c == true;
        contact.emailSent = row.Email_Sent__c == true;
        return contact;
    }

    public class GovernanceWrapper {
        @AuraEnabled public String coordinatorNarrative;
        @AuraEnabled public String racNarrative;
        @AuraEnabled public String inclusivityNarrative;
        @AuraEnabled public List<GovernanceContactWrapper> coordinators = new List<GovernanceContactWrapper>();
        @AuraEnabled public List<GovernanceContactWrapper> racMembers = new List<GovernanceContactWrapper>();
    }

    @AuraEnabled
    public static GovernanceWrapper getGovernance(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        Proposal__c proposal = [
            SELECT Programme_Coordination__c, External_Advisory_Commitee__c, Inclusivity_Resource_Sharing_Plan__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        GovernanceWrapper wrapper = new GovernanceWrapper();
        wrapper.coordinatorNarrative = proposal.Programme_Coordination__c;
        wrapper.racNarrative = proposal.External_Advisory_Commitee__c;
        wrapper.inclusivityNarrative = proposal.Inclusivity_Resource_Sharing_Plan__c;

        for (Additional_Partcipant__c row : [
            SELECT Id, Roles__c, Title__c, First_Name__c, Last_Name__c, Designation__c, Organisation__c, Email__c,
                   Nationality__c, Gender__c, Department__c, City_Town__c, District__c, State__c, Pincode__c,
                   Telephone__c, Expertise__c, Years_of_experience_as_independent_PI__c,
                   Notify_through_Email__c, Email_Sent__c
            FROM Additional_Partcipant__c
            WHERE Proposal__c = :proposalId
            AND Roles__c IN (:COORDINATOR_ROLE, :RAC_ROLE)
            ORDER BY CreatedDate ASC
        ]) {
            GovernanceContactWrapper contact = mapParticipant(row);
            if (row.Roles__c == COORDINATOR_ROLE) {
                wrapper.coordinators.add(contact);
            } else {
                wrapper.racMembers.add(contact);
            }
        }
        return wrapper;
    }

    /* ================================================================
       15. REVIEWERS / 16. DOCUMENT UPLOADS / 17. DECLARATIONS
       ================================================================ */

    public class ReviewerWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public Decimal slNo;
        @AuraEnabled public String name;
        @AuraEnabled public String email;
        @AuraEnabled public String affiliation;
        @AuraEnabled public String expertise;
        @AuraEnabled public String reason;
    }

    public class ReviewersWrapper {
        @AuraEnabled public Boolean wantsRestricted = false;
        @AuraEnabled public List<ReviewerWrapper> potential = new List<ReviewerWrapper>();
        @AuraEnabled public List<ReviewerWrapper> restricted = new List<ReviewerWrapper>();
    }

    @AuraEnabled
    public static ReviewersWrapper getReviewers(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        Proposal__c proposal = [
            SELECT Want_Restricted_Reviewer__c,
                   (SELECT Id, SL_No__c, Full_Name__c, Email__c, Affiliation__c, Area_of_expertise__c, Reason__c, Type__c
                    FROM Suggested_Reviewers__r
                    ORDER BY SL_No__c ASC NULLS LAST, CreatedDate ASC)
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        ReviewersWrapper wrapper = new ReviewersWrapper();
        wrapper.wantsRestricted = proposal.Want_Restricted_Reviewer__c == true;
        for (Suggested_Reviewer__c row : proposal.Suggested_Reviewers__r) {
            ReviewerWrapper reviewer = new ReviewerWrapper();
            reviewer.recordId = row.Id;
            reviewer.slNo = row.SL_No__c;
            reviewer.name = row.Full_Name__c;
            reviewer.email = row.Email__c;
            reviewer.affiliation = row.Affiliation__c;
            reviewer.expertise = row.Area_of_expertise__c;
            reviewer.reason = row.Reason__c;
            if (row.Type__c == 'Suggest') {
                wrapper.potential.add(reviewer);
            } else if (row.Type__c == 'Restrict') {
                wrapper.restricted.add(reviewer);
            }
        }
        return wrapper;
    }

    // The four optional final-section uploads. A document belongs to a category when
    // its name equals the category title or its S3 link sits in the category folder.
    public class FinalDocumentsWrapper {
        @AuraEnabled public List<AttachmentWrapper> equipment = new List<AttachmentWrapper>();
        @AuraEnabled public List<AttachmentWrapper> salary = new List<AttachmentWrapper>();
        @AuraEnabled public List<AttachmentWrapper> collaborator = new List<AttachmentWrapper>();
        @AuraEnabled public List<AttachmentWrapper> consent = new List<AttachmentWrapper>();
    }

    @AuraEnabled
    public static FinalDocumentsWrapper getFinalDocuments(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        Set<Id> associationIds = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : loadTeamAssociations(proposalId)) {
            associationIds.add(apa.Id);
        }

        FinalDocumentsWrapper wrapper = new FinalDocumentsWrapper();
        for (User_Documents__c doc : [
            SELECT Id, User_Document_Name__c, Document_Link__c
            FROM User_Documents__c
            WHERE (Proposal__c = :proposalId OR Applicant_Proposal_Association__c IN :associationIds)
            AND Stages__c = 'Full'
            ORDER BY CreatedDate ASC
        ]) {
            String url = doc.Document_Link__c;
            if (String.isBlank(url)) {
                continue;
            }
            String name = doc.User_Document_Name__c;
            AttachmentWrapper attachment = new AttachmentWrapper();
            attachment.recordId = doc.Id;
            attachment.url = url;
            attachment.name = attachmentDisplayName(null, url);
            if (name == 'MCG Final: Equipment quotation' || url.contains('/mcg-final-equipment/')) {
                wrapper.equipment.add(attachment);
            } else if (name == 'MCG Final: Host institution salary support letter' || url.contains('/mcg-final-salary/')) {
                wrapper.salary.add(attachment);
            } else if (name == 'MCG Final: Clinical collaborator support letter' || url.contains('/mcg-final-collaborator/')) {
                wrapper.collaborator.add(attachment);
            } else if (name == 'MCG Final: Informed consent template' || url.contains('/mcg-final-consent/')) {
                wrapper.consent.add(attachment);
            }
        }
        return wrapper;
    }

    public class DeclarationWrapper {
        @AuraEnabled public Id associationId;
        @AuraEnabled public String name;
        @AuraEnabled public String email;
        @AuraEnabled public String piRole; // lead | pi | unassigned
        @AuraEnabled public String risk; // Yes | No | null
        @AuraEnabled public String riskDetails;
        @AuraEnabled public List<String> interests = new List<String>(); // raw picklist values
        @AuraEnabled public List<String> agreements = new List<String>(); // raw picklist values
        // The five acknowledgements in the order shown on screen (Declaration_1, 2, 5, 4, 3).
        @AuraEnabled public List<Boolean> terms = new List<Boolean>();
        @AuraEnabled public String status; // Draft | Complete
        @AuraEnabled public Datetime completedAt;
        @AuraEnabled public Datetime savedAt;
    }

    @AuraEnabled
    public static List<DeclarationWrapper> getDeclarations(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        List<DeclarationWrapper> declarations = new List<DeclarationWrapper>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, PI_Role__c, Contact__r.Name, Contact__r.Email,
                   Risk_Identified__c, Give_Brief_Details__c, Conflicts_of_interest__c, Will_the_proposed_research_use__c,
                   Declaration_1__c, Declaration_2__c, Declaration_3__c, Declaration_4__c, Declaration_5__c,
                   Declaration_Status__c, Declaration_Completed_At__c, Declaration_Last_Saved_At__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND Type__c = 'Applicant'
            AND Contact__c != NULL
            ORDER BY CreatedDate ASC
        ]) {
            DeclarationWrapper declaration = new DeclarationWrapper();
            declaration.associationId = apa.Id;
            declaration.name = apa.Contact__r.Name;
            declaration.email = apa.Contact__r.Email;
            declaration.piRole = apa.PI_Role__c == 'Team Lead PI' ? 'lead' : (CollaborativeRoles.isMember(apa.PI_Role__c) ? 'pi' : 'unassigned');
            declaration.risk = apa.Risk_Identified__c;
            declaration.riskDetails = apa.Give_Brief_Details__c;
            declaration.interests = splitMultiPicklist(apa.Conflicts_of_interest__c);
            declaration.agreements = splitMultiPicklist(apa.Will_the_proposed_research_use__c);
            declaration.terms = new List<Boolean>{
                apa.Declaration_1__c == true,
                apa.Declaration_2__c == true,
                apa.Declaration_5__c == true,
                apa.Declaration_4__c == true,
                apa.Declaration_3__c == true
            };
            declaration.status = apa.Declaration_Status__c;
            declaration.completedAt = apa.Declaration_Completed_At__c;
            declaration.savedAt = apa.Declaration_Last_Saved_At__c;
            declarations.add(declaration);
        }
        return declarations;
    }

    /* ================================================================
       13. OTHER ROLES / 14. COLLABORATION
       ================================================================ */

    public class SponsorWrapper {
        @AuraEnabled public Id associationId;
        @AuraEnabled public String institution;
        @AuraEnabled public String name;
        @AuraEnabled public String email;
        @AuraEnabled public Boolean notifyRequested;
        @AuraEnabled public Boolean emailSent;
        @AuraEnabled public String invitationLink;
        // Document_URL_for_Full__c - the sponsor's uploaded Full-stage document
        @AuraEnabled public String documentUrl;
    }

    // One card per investigator, with their chosen alternate (if any).
    public class AlternateWrapper {
        @AuraEnabled public Id associationId; // the PI's Applicant_Proposal_Association__c
        @AuraEnabled public String piName;
        @AuraEnabled public String piEmail;
        @AuraEnabled public String piRole; // lead | pi | unassigned
        @AuraEnabled public String institution;
        @AuraEnabled public Id alternateRecordId;
        @AuraEnabled public String alternateName;
        @AuraEnabled public String alternateEmail;
        @AuraEnabled public Boolean hasThreeYearsExperience;
        @AuraEnabled public Boolean notified;
        @AuraEnabled public Boolean emailSent;
    }

    public class OtherRolesWrapper {
        @AuraEnabled public List<SponsorWrapper> sponsors = new List<SponsorWrapper>();
        @AuraEnabled public List<AlternateWrapper> alternates = new List<AlternateWrapper>();
    }

    @AuraEnabled
    public static OtherRolesWrapper getOtherRoles(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        OtherRolesWrapper wrapper = new OtherRolesWrapper();

        for (Proposal_Participant_Association__c row : [
            SELECT Id, Roles__c, Notify_through_Email__c, Email_Sent__c, Invitation_Link__c, Document_URL_for_Full__c,
                   Participant__r.Name, Participant__r.Email, Participant__r.Account.Name
            FROM Proposal_Participant_Association__c
            WHERE Proposal__c = :proposalId
            AND Roles__c = 'Sponsor'
            ORDER BY CreatedDate ASC
        ]) {
            SponsorWrapper sponsor = new SponsorWrapper();
            sponsor.associationId = row.Id;
            if (row.Participant__r != null) {
                sponsor.name = row.Participant__r.Name;
                sponsor.email = row.Participant__r.Email;
                sponsor.institution = row.Participant__r.Account != null ? row.Participant__r.Account.Name : null;
            }
            sponsor.notifyRequested = row.Notify_through_Email__c == true;
            sponsor.emailSent = row.Email_Sent__c == true;
            sponsor.invitationLink = row.Invitation_Link__c;
            sponsor.documentUrl = row.Document_URL_for_Full__c;
            wrapper.sponsors.add(sponsor);
        }

        Map<Id, Additional_Partcipant__c> alternateByPi = new Map<Id, Additional_Partcipant__c>();
        for (Additional_Partcipant__c row : [
            SELECT Id, Applicant_Proposal_Association__c, Has_Three_Years_Experience__c,
                   Notify_through_Email__c, Email_Sent__c, Contact__r.Name, Contact__r.Email
            FROM Additional_Partcipant__c
            WHERE Proposal__c = :proposalId
            AND Roles__c = 'Alternate PI'
            AND Applicant_Proposal_Association__c != NULL
            ORDER BY CreatedDate ASC
        ]) {
            if (!alternateByPi.containsKey(row.Applicant_Proposal_Association__c)) {
                alternateByPi.put(row.Applicant_Proposal_Association__c, row);
            }
        }

        for (Applicant_Proposal_Association__c apa : loadTeamAssociations(proposalId)) {
            AlternateWrapper card = new AlternateWrapper();
            card.associationId = apa.Id;
            card.piName = apa.Contact__r.Name;
            card.piEmail = apa.Contact__r.Email;
            card.piRole = apa.PI_Role__c == 'Team Lead PI' ? 'lead' : (CollaborativeRoles.isMember(apa.PI_Role__c) ? 'pi' : 'unassigned');
            card.institution = apa.Contact__r.Account != null ? apa.Contact__r.Account.Name : null;
            Additional_Partcipant__c alternate = alternateByPi.get(apa.Id);
            if (alternate != null) {
                card.alternateRecordId = alternate.Id;
                card.alternateName = alternate.Contact__r != null ? alternate.Contact__r.Name : null;
                card.alternateEmail = alternate.Contact__r != null ? alternate.Contact__r.Email : null;
                card.hasThreeYearsExperience = alternate.Has_Three_Years_Experience__c == true;
                card.notified = alternate.Notify_through_Email__c == true;
                card.emailSent = alternate.Email_Sent__c == true;
            }
            wrapper.alternates.add(card);
        }
        return wrapper;
    }

    public class CollaborationWrapper {
        @AuraEnabled public Boolean collaborates = true; // "Do you propose to collaborate ...?"
        @AuraEnabled public List<GovernanceContactWrapper> collaborators = new List<GovernanceContactWrapper>();
    }

    @AuraEnabled
    public static CollaborationWrapper getCollaboration(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        Proposal__c proposal = [
            SELECT Scientific_Medical_Academic_colleagues__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        CollaborationWrapper wrapper = new CollaborationWrapper();
        // A checkbox is never null: ticked = Yes, unticked = No (the applicant portal
        // reads the same unticked value as "false" and shows No).
        wrapper.collaborates = proposal.Scientific_Medical_Academic_colleagues__c == true;

        for (Additional_Partcipant__c row : [
            SELECT Id, Roles__c, Title__c, First_Name__c, Last_Name__c, Designation__c, Organisation__c, Email__c,
                   Nationality__c, Gender__c, Department__c, City_Town__c, District__c, State__c, Pincode__c,
                   Telephone__c, Expertise__c, Years_of_experience_as_independent_PI__c,
                   Notify_through_Email__c, Email_Sent__c,
                   Extent_and_nature_of_collaboration__c, Will_the_collaboration_require_MTA__c,
                   (SELECT Document_Link__c FROM User_Documents__r ORDER BY CreatedDate DESC)
            FROM Additional_Partcipant__c
            WHERE Proposal__c = :proposalId
            AND Roles__c = 'Collaborator'
            ORDER BY CreatedDate ASC
        ]) {
            GovernanceContactWrapper contact = mapParticipant(row);
            contact.extentOfCollaboration = row.Extent_and_nature_of_collaboration__c;
            contact.mtaRequired = row.Will_the_collaboration_require_MTA__c;
            for (User_Documents__c doc : row.User_Documents__r) {
                if (String.isNotBlank(doc.Document_Link__c)) {
                    contact.documentUrl = doc.Document_Link__c;
                    break;
                }
            }
            wrapper.collaborators.add(contact);
        }
        return wrapper;
    }

    /* ================================================================
       8. ANIMAL EXPERIMENTS
       ================================================================ */

    private static final List<String> ANIMAL_ANSWER_FIELDS = new List<String>{
        'CCSEA_registration_number__c',
        'Proposed_source_of_the_animals__c',
        'severity_of_the_procedures_on_the_animal__c',
        'Any_procedures_of_substantial_Severity__c',
        'Why_is_animal_use_necessary__c',
        'Why_is_are_the_species_most_appropriate__c',
        'Sample_size_justification_and_Power__c',
        'biohazards_associated__c',
        'Protocol_for_waste_management__c',
        'Describe_procedure_to_be_implemented__c',
        'Exprmnt_on_animals_terminal__c',
        'Provide_details_of_source_of_stem_cellst__c',
        'Reviewed_by_IAEC_with_timelines__c',
        'if_not_reviewed_by_IAEC_With_Timelines__c'
    };

    public class AnimalRowWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String species;
        @AuraEnabled public String strain;
        @AuraEnabled public String animalGroup;
        @AuraEnabled public String title;
        @AuraEnabled public Decimal count;
    }

    public class AnimalExperimentsWrapper {
        @AuraEnabled public Boolean hasRecord = false;
        @AuraEnabled public String workToggle = ''; // Yes | No | '' (unanswered)
        @AuraEnabled public Boolean involvesAnimals = false;
        @AuraEnabled public Boolean involvesAnimalTissue = false;
        @AuraEnabled public Boolean involvesStemCells = false;
        @AuraEnabled public String formalApproval = ''; // Yes | No | ''
        @AuraEnabled public Map<String, String> answers = new Map<String, String>(); // keyed by Animals__c API name
        @AuraEnabled public List<String> species = new List<String>();
        @AuraEnabled public String otherAnimalNames;
        @AuraEnabled public List<AnimalRowWrapper> rows = new List<AnimalRowWrapper>();
    }

    private static List<String> splitMultiPicklist(String value) {
        List<String> parts = new List<String>();
        if (String.isNotBlank(value)) {
            for (String part : value.split(';')) {
                if (String.isNotBlank(part)) {
                    parts.add(part.trim());
                }
            }
        }
        return parts;
    }

    @AuraEnabled
    public static AnimalExperimentsWrapper getAnimalExperiments(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        AnimalExperimentsWrapper wrapper = new AnimalExperimentsWrapper();

        List<Animals__c> animals = [
            SELECT Id,
                   Proposal__r.No_Work_on_animals_or_animal_tissue__c,
                   Species_used__c,
                   My_Proposal_Involves__c,
                   Other_Animal_Names_to_be_Used__c,
                   Proposal_Carried_out_on_animals__c,
                   CCSEA_registration_number__c,
                   Proposed_source_of_the_animals__c,
                   severity_of_the_procedures_on_the_animal__c,
                   Any_procedures_of_substantial_Severity__c,
                   Why_is_animal_use_necessary__c,
                   Why_is_are_the_species_most_appropriate__c,
                   Sample_size_justification_and_Power__c,
                   biohazards_associated__c,
                   Protocol_for_waste_management__c,
                   Describe_procedure_to_be_implemented__c,
                   Exprmnt_on_animals_terminal__c,
                   Provide_details_of_source_of_stem_cellst__c,
                   Reviewed_by_IAEC_with_timelines__c,
                   if_not_reviewed_by_IAEC_With_Timelines__c,
                   (SELECT Id, Animal_Species__c, Animal_Strain__c, Group__c, Experiment_Title__c, No_of_Animals__c
                    FROM Animal_Species__r
                    ORDER BY CreatedDate ASC)
            FROM Animals__c
            WHERE Proposal__c = :proposalId
            ORDER BY CreatedDate ASC
            LIMIT 1
        ];
        if (animals.isEmpty()) {
            return wrapper;
        }

        Animals__c animal = animals[0];
        wrapper.hasRecord = true;

        Set<String> involves = new Set<String>();
        for (String value : splitMultiPicklist(animal.My_Proposal_Involves__c)) {
            involves.add(value.toLowerCase());
        }
        wrapper.involvesAnimals = involves.contains('the use of animals');
        wrapper.involvesAnimalTissue = involves.contains('the use of animal tissue');
        wrapper.involvesStemCells = involves.contains('the use of non-human stem cells');

        Boolean noWork = animal.Proposal__r != null && animal.Proposal__r.No_Work_on_animals_or_animal_tissue__c == 'No';
        wrapper.workToggle = noWork ? 'No' : (!involves.isEmpty() ? 'Yes' : '');
        wrapper.formalApproval = animal.Proposal_Carried_out_on_animals__c == true ? 'Yes' : 'No';

        for (String fieldName : ANIMAL_ANSWER_FIELDS) {
            wrapper.answers.put(fieldName, (String) animal.get(fieldName));
        }
        wrapper.species = splitMultiPicklist(animal.Species_used__c);
        wrapper.otherAnimalNames = animal.Other_Animal_Names_to_be_Used__c;

        for (Animal_Species__c row : animal.Animal_Species__r) {
            AnimalRowWrapper item = new AnimalRowWrapper();
            item.recordId = row.Id;
            item.species = row.Animal_Species__c;
            item.strain = row.Animal_Strain__c;
            item.animalGroup = row.Group__c;
            item.title = row.Experiment_Title__c;
            item.count = row.No_of_Animals__c;
            wrapper.rows.add(item);
        }
        return wrapper;
    }

    /* ================================================================
       9. BUDGET AND JUSTIFICATION (tabs A - K; L is totalled in the LWC)
       ================================================================ */

    // Staff, materials, access charges, miscellaneous and animal associated costs
    // all share this shape: a label plus an amount for each of the five years.
    public class YearRowWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String label;
        @AuraEnabled public List<Decimal> years = new List<Decimal>();
    }

    public class PiSalaryWrapper {
        @AuraEnabled public Id associationId;
        @AuraEnabled public String name;
        @AuraEnabled public String institution;
        @AuraEnabled public List<Decimal> years = new List<Decimal>();
    }

    public class TrainingRowWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public Decimal count;
        @AuraEnabled public String institution;
        @AuraEnabled public Decimal months;
        @AuraEnabled public String year;
        @AuraEnabled public Decimal cost;
    }

    public class EquipmentRowWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String name;
        @AuraEnabled public String yearRequired;
        @AuraEnabled public Decimal quantity;
        @AuraEnabled public Decimal costPerItem;
        @AuraEnabled public Decimal maintenance;
        @AuraEnabled public Decimal contribution;
    }

    public class AnimalCostRowWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String species;
        @AuraEnabled public String strain;
        @AuraEnabled public Decimal noOfAnimals;
        @AuraEnabled public Decimal purchaseCost;
        @AuraEnabled public String purchaseYear;
        @AuraEnabled public String purchaseSource;
        @AuraEnabled public Decimal maintenanceCost;
        @AuraEnabled public String maintenanceYear;
        @AuraEnabled public String maintenanceInstitute;
        @AuraEnabled public Decimal procedureCost;
        @AuraEnabled public String procedureYear;
        @AuraEnabled public String procedureInstitute;
    }

    public class BudgetWrapper {
        @AuraEnabled public Id leadAssociationId;
        @AuraEnabled public List<PiSalaryWrapper> piSalaries = new List<PiSalaryWrapper>();
        @AuraEnabled public String piJustification;
        @AuraEnabled public List<YearRowWrapper> staff = new List<YearRowWrapper>();
        @AuraEnabled public String staffJustification;
        @AuraEnabled public List<TrainingRowWrapper> internships = new List<TrainingRowWrapper>();
        @AuraEnabled public String internshipJustification;
        @AuraEnabled public List<TrainingRowWrapper> facultyTraining = new List<TrainingRowWrapper>();
        @AuraEnabled public String facultyTrainingJustification;
        @AuraEnabled public List<YearRowWrapper> materials = new List<YearRowWrapper>();
        @AuraEnabled public String materialsJustification;
        @AuraEnabled public List<EquipmentRowWrapper> equipment = new List<EquipmentRowWrapper>();
        @AuraEnabled public String equipmentJustification;
        @AuraEnabled public List<YearRowWrapper> accessCharges = new List<YearRowWrapper>();
        @AuraEnabled public String accessChargesJustification;
        @AuraEnabled public List<AnimalCostRowWrapper> animalCosts = new List<AnimalCostRowWrapper>();
        @AuraEnabled public List<YearRowWrapper> animalAssociatedCosts = new List<YearRowWrapper>();
        @AuraEnabled public String animalPurchaseJustification;
        @AuraEnabled public String animalMaintenanceJustification;
        @AuraEnabled public String animalProcedureJustification;
        @AuraEnabled public String animalAssociatedJustification;
        @AuraEnabled public String travelYear;
        @AuraEnabled public Decimal travelCost;
        @AuraEnabled public String travelJustification;
        // Year-wise travel cost (Travel_to_Meeting_Cost_Year1..5__c on the lead's association).
        @AuraEnabled public List<Decimal> travelYears = new List<Decimal>();
        @AuraEnabled public List<YearRowWrapper> miscellaneous = new List<YearRowWrapper>();
        @AuraEnabled public String miscellaneousJustification;
        @AuraEnabled public List<Decimal> flexibleYears = new List<Decimal>();
        @AuraEnabled public Decimal flexibleTotal;
        @AuraEnabled public List<Decimal> subtotalYears = new List<Decimal>();
        @AuraEnabled public Decimal subtotalTotal;
        @AuraEnabled public Decimal flexiblePercent;
        // Scheme-driven budget settings (budgetPolicy / budgetFundingConfig in the applicant portal).
        @AuraEnabled public Integer yearCount = 5; // Scheme_Items__r.Duration__c, 1-5
        @AuraEnabled public Decimal overheadPercent = 0; // Yearly_Scheme__r.FA_Percent__c, blank = 0
        @AuraEnabled public Decimal budgetCap; // Proposal__c.Budget_Cap__c
        @AuraEnabled public String animalWorkAnswer; // Yes | No | blank
    }

    // Reads {n} = 1..5 variants of a field name off a record, e.g. 'Year_{n}__c'.
    private static List<Decimal> yearValues(SObject record, String template) {
        List<Decimal> values = new List<Decimal>();
        for (Integer i = 1; i <= 5; i++) {
            values.add((Decimal) record.get(template.replace('{n}', String.valueOf(i))));
        }
        return values;
    }

    private static TrainingRowWrapper toTrainingRow(Training_Budget__c row) {
        TrainingRowWrapper item = new TrainingRowWrapper();
        item.recordId = row.Id;
        item.count = row.Number_of_Participants__c;
        item.institution = row.Location_Host_Institution__c;
        item.months = row.Duration_in_Months__c;
        item.year = row.Year_of_Grant__c;
        item.cost = row.Total_Cost__c;
        return item;
    }

    private static YearRowWrapper toStaffBudgetRow(Staff_Budget__c row, String label) {
        YearRowWrapper item = new YearRowWrapper();
        item.recordId = row.Id;
        item.label = label;
        item.years = yearValues(row, 'Year_{n}__c');
        return item;
    }

    // All budget tabs belong to the lead investigator's Applicant_Proposal_Association__c,
    // except the PI salaries tab which lists every investigator.
    @AuraEnabled
    public static BudgetWrapper getBudget(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        BudgetWrapper budget = new BudgetWrapper();

        Proposal__c budgetProposal = [
            SELECT Budget_Cap__c,
                   No_Work_on_animals_or_animal_tissue__c,
                   Yearly_Scheme__r.FA_Percent__c,
                   Yearly_Scheme__r.Scheme_Items__r.Duration__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        budget.budgetCap = budgetProposal.Budget_Cap__c;
        budget.animalWorkAnswer = budgetProposal.No_Work_on_animals_or_animal_tissue__c;
        if (budgetProposal.Yearly_Scheme__r != null) {
            if (budgetProposal.Yearly_Scheme__r.FA_Percent__c != null) {
                budget.overheadPercent = budgetProposal.Yearly_Scheme__r.FA_Percent__c;
            }
            Scheme_Items__c schemeItem = budgetProposal.Yearly_Scheme__r.Scheme_Items__r;
            if (schemeItem != null && schemeItem.Duration__c != null) {
                Integer duration = Integer.valueOf(schemeItem.Duration__c);
                if (duration >= 1 && duration <= 5) {
                    budget.yearCount = duration;
                }
            }
        }

        List<Applicant_Proposal_Association__c> team = [
            SELECT Id,
                   PI_Role__c,
                   Contact__r.Name,
                   Contact__r.Account.Name,
                   Personal_Salary_Year1__c, Personal_Salary_Year2__c, Personal_Salary_Year3__c,
                   Personal_Salary_Year4__c, Personal_Salary_Year5__c,
                   Personal_Support_Justification__c,
                   Staff_and_Salary_Justification__c,
                   Material_Justification__c,
                   Access_Charges_Justification__c,
                   Equipment_Justification__c,
                   Miscellaneous_Justification__c,
                   Internship_Cost_Justification__c,
                   Faculty_Training_Cost_Justification__c,
                   Travel_to_Meetings_Cost__c,
                   Travel_to_Meetings_Year__c,
                   Travel_to_Meetings_Justification__c,
                   Travel_to_Meeting_Cost_Year1__c, Travel_to_Meeting_Cost_Year2__c, Travel_to_Meeting_Cost_Year3__c,
                   Travel_to_Meeting_Cost_Year4__c, Travel_to_Meeting_Cost_Year5__c,
                   FA_for_Year1__c, FA_for_Year2__c, FA_for_Year3__c, FA_for_Year4__c, FA_for_Year5__c,
                   Total_FA_cost__c,
                   FA_Percent__c,
                   A_to_J_Cost_Year1__c, A_to_J_Cost_Year2__c, A_to_J_Cost_Year3__c,
                   A_to_J_Cost_Year4__c, A_to_J_Cost_Year5__c,
                   A_to_J_Cost_Total__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND Type__c = 'Applicant'
            AND Contact__c != NULL
            ORDER BY CreatedDate ASC
        ];
        if (team.isEmpty()) {
            return budget;
        }

        Applicant_Proposal_Association__c lead = team[0];
        for (Applicant_Proposal_Association__c apa : team) {
            if (apa.PI_Role__c == 'Team Lead PI') {
                lead = apa;
                break;
            }
        }
        budget.leadAssociationId = lead.Id;

        // A. Salaries for PIs - investigators with at least one yearly amount
        for (Applicant_Proposal_Association__c apa : team) {
            List<Decimal> salaries = yearValues(apa, 'Personal_Salary_Year{n}__c');
            Boolean hasAmount = false;
            for (Decimal amount : salaries) {
                hasAmount = hasAmount || amount != null;
            }
            if (hasAmount) {
                PiSalaryWrapper pi = new PiSalaryWrapper();
                pi.associationId = apa.Id;
                pi.name = apa.Contact__r.Name;
                pi.institution = apa.Contact__r.Account != null ? apa.Contact__r.Account.Name : null;
                pi.years = salaries;
                budget.piSalaries.add(pi);
            }
        }
        budget.piJustification = lead.Personal_Support_Justification__c;
        budget.staffJustification = lead.Staff_and_Salary_Justification__c;
        budget.materialsJustification = lead.Material_Justification__c;
        budget.accessChargesJustification = lead.Access_Charges_Justification__c;
        budget.equipmentJustification = lead.Equipment_Justification__c;
        budget.miscellaneousJustification = lead.Miscellaneous_Justification__c;
        budget.internshipJustification = lead.Internship_Cost_Justification__c;
        budget.facultyTrainingJustification = lead.Faculty_Training_Cost_Justification__c;
        budget.travelCost = lead.Travel_to_Meetings_Cost__c;
        budget.travelYear = lead.Travel_to_Meetings_Year__c;
        budget.travelJustification = lead.Travel_to_Meetings_Justification__c;
        budget.travelYears = yearValues(lead, 'Travel_to_Meeting_Cost_Year{n}__c');
        budget.flexibleYears = yearValues(lead, 'FA_for_Year{n}__c');
        budget.flexibleTotal = lead.Total_FA_cost__c;
        budget.flexiblePercent = lead.FA_Percent__c;
        budget.subtotalYears = yearValues(lead, 'A_to_J_Cost_Year{n}__c');
        budget.subtotalTotal = lead.A_to_J_Cost_Total__c;

        // B, E, G - Staff_Budget__c rows, told apart by record type
        for (Staff_Budget__c row : [
            SELECT Id, Job_Title__c, Other_Job_title__c, Material_Name__c,
                   Year_1__c, Year_2__c, Year_3__c, Year_4__c, Year_5__c,
                   RecordType.DeveloperName
            FROM Staff_Budget__c
            WHERE Applicant_Proposal_Association__c = :lead.Id
            ORDER BY CreatedDate ASC
        ]) {
            String recordType = row.RecordType != null ? row.RecordType.DeveloperName : null;
            if (recordType == 'Staff') {
                String title = row.Job_Title__c == 'Other'
                    ? 'Other: ' + (row.Other_Job_title__c != null ? row.Other_Job_title__c : '')
                    : row.Job_Title__c;
                budget.staff.add(toStaffBudgetRow(row, title));
            } else if (recordType == 'Materials_and_Consumables') {
                budget.materials.add(toStaffBudgetRow(row, row.Material_Name__c));
            } else if (recordType == 'Access_Charges') {
                budget.accessCharges.add(toStaffBudgetRow(row, row.Material_Name__c));
            }
        }

        // C, D - Training_Budget__c
        for (Training_Budget__c row : [
            SELECT Id, Number_of_Participants__c, Location_Host_Institution__c, Duration_in_Months__c,
                   Year_of_Grant__c, Total_Cost__c, Training_Type__c
            FROM Training_Budget__c
            WHERE Applicant_Proposal_Association__c = :lead.Id
            ORDER BY Sort_Order__c ASC NULLS LAST, CreatedDate ASC
        ]) {
            if (row.Training_Type__c == 'Internship') {
                budget.internships.add(toTrainingRow(row));
            } else if (row.Training_Type__c == 'Faculty Training') {
                budget.facultyTraining.add(toTrainingRow(row));
            }
        }

        // F - Equipment__c
        for (Equipment__c row : [
            SELECT Id, Equipment_Name__c, Year_Required__c, Quantity__c, Cost_per_Item__c,
                   Maintain_Charges__c, Contribution_from_other_sources__c
            FROM Equipment__c
            WHERE Applicant_Proposal_Association__c = :lead.Id
            ORDER BY CreatedDate ASC
        ]) {
            EquipmentRowWrapper item = new EquipmentRowWrapper();
            item.recordId = row.Id;
            item.name = row.Equipment_Name__c;
            item.yearRequired = row.Year_Required__c;
            item.quantity = row.Quantity__c;
            item.costPerItem = row.Cost_per_Item__c;
            item.maintenance = row.Maintain_Charges__c;
            item.contribution = row.Contribution_from_other_sources__c;
            budget.equipment.add(item);
        }

        // J - Miscellaneous__c
        for (Miscellaneous__c row : [
            SELECT Id, Cost_Description__c, Year_1_Cost__c, Year_2_Cost__c, Year_3_Cost__c, Year_4_Cost__c, Year_5_Cost__c
            FROM Miscellaneous__c
            WHERE Applicant_Proposal_Association__c = :lead.Id
            ORDER BY CreatedDate ASC
        ]) {
            YearRowWrapper item = new YearRowWrapper();
            item.recordId = row.Id;
            item.label = row.Cost_Description__c;
            item.years = yearValues(row, 'Year_{n}_Cost__c');
            budget.miscellaneous.add(item);
        }

        // H - Animals: species rows plus associated costs
        List<Animals__c> animals = [
            SELECT Id,
                   Animal_Purchase_Cost_Justification__c,
                   Animal_Maintenance_Cost_Justification__c,
                   Animal_Exp_Procedure_Cost_Justification__c,
                   Animal_Associated_Cost_Justification__c,
                   (SELECT Id, Animal_Species__c, Animal_Strain__c, No_of_Animals__c,
                           Purchase_cost_per_animal__c, Purchase_Year_Required__c, Source_of_supply__c,
                           Maintenance_cost_per_animal__c, Maintenance_Year_Required__c, Institute_Place_for_Maintenance__c,
                           Exp_Procedure_cost_per_animal__c, Exp_Procedure_Year_Required__c, Institute_Place_for_Exp_Procedure__c
                    FROM Animal_Species__r
                    ORDER BY CreatedDate ASC),
                   (SELECT Id, Cost_Description__c, Year_1_Cost__c, Year_2_Cost__c, Year_3_Cost__c, Year_4_Cost__c, Year_5_Cost__c
                    FROM Animal_Associated_costs__r
                    ORDER BY CreatedDate ASC)
            FROM Animals__c
            WHERE Proposal__c = :proposalId
            ORDER BY CreatedDate ASC
            LIMIT 1
        ];
        if (!animals.isEmpty()) {
            Animals__c animal = animals[0];
            budget.animalPurchaseJustification = animal.Animal_Purchase_Cost_Justification__c;
            budget.animalMaintenanceJustification = animal.Animal_Maintenance_Cost_Justification__c;
            budget.animalProcedureJustification = animal.Animal_Exp_Procedure_Cost_Justification__c;
            budget.animalAssociatedJustification = animal.Animal_Associated_Cost_Justification__c;
            for (Animal_Species__c row : animal.Animal_Species__r) {
                AnimalCostRowWrapper item = new AnimalCostRowWrapper();
                item.recordId = row.Id;
                item.species = row.Animal_Species__c;
                item.strain = row.Animal_Strain__c;
                item.noOfAnimals = row.No_of_Animals__c;
                item.purchaseCost = row.Purchase_cost_per_animal__c;
                item.purchaseYear = row.Purchase_Year_Required__c;
                item.purchaseSource = row.Source_of_supply__c;
                item.maintenanceCost = row.Maintenance_cost_per_animal__c;
                item.maintenanceYear = row.Maintenance_Year_Required__c;
                item.maintenanceInstitute = row.Institute_Place_for_Maintenance__c;
                item.procedureCost = row.Exp_Procedure_cost_per_animal__c;
                item.procedureYear = row.Exp_Procedure_Year_Required__c;
                item.procedureInstitute = row.Institute_Place_for_Exp_Procedure__c;
                budget.animalCosts.add(item);
            }
            for (Animal_Associated_costs__c row : animal.Animal_Associated_costs__r) {
                YearRowWrapper item = new YearRowWrapper();
                item.recordId = row.Id;
                item.label = row.Cost_Description__c;
                item.years = yearValues(row, 'Year_{n}_Cost__c');
                budget.animalAssociatedCosts.add(item);
            }
        }
        return budget;
    }

    /* ================================================================
       6. PROGRAMME INTEGRATION
       ================================================================ */

    public class InvestigatorRoleWrapper {
        @AuraEnabled public Id associationId;
        @AuraEnabled public String name;
        @AuraEnabled public String typeLabel; // Team Lead PI | Team PI
        @AuraEnabled public String role; // rich text
        @AuraEnabled public String objectives; // rich text
        @AuraEnabled public Decimal hours;
    }

    public class ProgrammeIntegrationWrapper {
        @AuraEnabled public String collaboration;
        @AuraEnabled public String institutionalSupport;
        @AuraEnabled public String teamManagement;
        @AuraEnabled public String leadExperience;
        @AuraEnabled public String riskMitigation;
        @AuraEnabled public List<InvestigatorRoleWrapper> investigators = new List<InvestigatorRoleWrapper>();
    }

    @AuraEnabled
    public static ProgrammeIntegrationWrapper getProgrammeIntegration(Id proposalId) {
        assertCollaborativeProposal(proposalId);

        Proposal__c proposal = [
            SELECT Id,
                   Collaboration__c,
                   Institutional_Support__c,
                   Team_Structure_Management__c,
                   Lead_PI_Experience__c,
                   Risks_Mitigation__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];

        ProgrammeIntegrationWrapper wrapper = new ProgrammeIntegrationWrapper();
        wrapper.collaboration = proposal.Collaboration__c;
        wrapper.institutionalSupport = proposal.Institutional_Support__c;
        wrapper.teamManagement = proposal.Team_Structure_Management__c;
        wrapper.leadExperience = proposal.Lead_PI_Experience__c;
        wrapper.riskMitigation = proposal.Risks_Mitigation__c;

        // Team Lead PI first, then the other investigators in the order they were added.
        List<InvestigatorRoleWrapper> leads = new List<InvestigatorRoleWrapper>();
        List<InvestigatorRoleWrapper> others = new List<InvestigatorRoleWrapper>();
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, PI_Role__c, Contact__r.Name, Role_in_the_Project__c, Link_to_Objectives__c, Proposed_Hours_Week__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND Type__c = 'Applicant'
            AND Contact__c != NULL
            ORDER BY CreatedDate ASC
        ]) {
            InvestigatorRoleWrapper investigator = new InvestigatorRoleWrapper();
            investigator.associationId = apa.Id;
            investigator.name = apa.Contact__r.Name;
            investigator.typeLabel = apa.PI_Role__c == 'Team Lead PI' ? 'Team Lead PI' : (apa.PI_Role__c == CollaborativeRoles.CO_INVESTIGATOR ? CollaborativeRoles.CO_INVESTIGATOR : 'Team PI');
            investigator.role = apa.Role_in_the_Project__c;
            investigator.objectives = apa.Link_to_Objectives__c;
            investigator.hours = apa.Proposed_Hours_Week__c;
            if (apa.PI_Role__c == 'Team Lead PI') {
                leads.add(investigator);
            } else {
                others.add(investigator);
            }
        }
        wrapper.investigators.addAll(leads);
        wrapper.investigators.addAll(others);
        return wrapper;
    }

    /* ================================================================
       7. HUMAN PARTICIPANTS
       ================================================================ */

    private static final String CONSENT_DOCUMENT_NAME = 'Consent Attachment';
    private static final String COLLABORATOR_DOCUMENT_NAME = 'Clinical Collaborator Letter';

    public class HumanParticipantsWrapper {
        // Answer to "Does your proposal include working with human participants, ...?"
        @AuraEnabled public Boolean hasHumanElement = true;
        @AuraEnabled public Boolean hasDetails = false; // a Human__c record exists
        @AuraEnabled public Boolean involvesHumanParticipants = false;
        @AuraEnabled public Boolean involvesStemCells = false;
        @AuraEnabled public Boolean involvesPersonalData = false;
        @AuraEnabled public Boolean involvesBiologicalSamples = false;

        @AuraEnabled public String sampleSize;
        @AuraEnabled public String populationChars;
        @AuraEnabled public String eligibility;
        @AuraEnabled public Decimal ageMin;
        @AuraEnabled public Decimal ageMax;
        @AuraEnabled public String recruitment;
        @AuraEnabled public String timeline;
        @AuraEnabled public String humanRegulatory;

        @AuraEnabled public String stemCellSource;
        @AuraEnabled public String stemCellRegulatory;
        @AuraEnabled public String stemCellBiohazards;
        @AuraEnabled public String stemCellWaste;

        @AuraEnabled public String personalDataSource;
        @AuraEnabled public String personalDataRegulatory;
        @AuraEnabled public String personalDataPrivacy;

        @AuraEnabled public String biologicalSamplesSource;
        @AuraEnabled public String biologicalSamplesRegulatory;
        @AuraEnabled public String biologicalSamplesBiohazards;

        @AuraEnabled public String hospitalOption; // the picklist label as saved
        @AuraEnabled public String hospitalDetails;
        @AuraEnabled public Boolean requiresConsent = false;
        @AuraEnabled public AttachmentWrapper collaboratorLetter;
        @AuraEnabled public AttachmentWrapper consentDocument;
    }

    @AuraEnabled
    public static HumanParticipantsWrapper getHumanParticipants(Id proposalId) {
        assertCollaborativeProposal(proposalId);

        Proposal__c proposal = [
            SELECT Id, Includes_Human_Participants_Stem_Cells__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        String flag = proposal.Includes_Human_Participants_Stem_Cells__c;

        HumanParticipantsWrapper wrapper = new HumanParticipantsWrapper();
        List<Human__c> humans = [
            SELECT Id,
                   My_Project_Involve__c,
                   Size_cal_including_statiscal_analysis__c,
                   Study_Population_Characteristics__c,
                   Eligibility_criteria__c,
                   Age_Minimum__c,
                   Age_Maximum__c,
                   Retention_and_retention_plan__c,
                   Timeline__c,
                   HumaRegulatory_bodies_for_ethical_review__c,
                   Details_of_stem_Cell_experiment_nature__c,
                   regulatory_bodies_human_stem_cells__c,
                   Biohazards_SafetyPrecaution__c,
                   What_is_Protocol_for_waste_management__c,
                   Details_of_source_of_personal_data__c,
                   PersonalRegulatorybodiesethicalreview__c,
                   Measure_taken_to_protect_privacy_rights__c,
                   Biological_samples_nature_of_experimnt__c,
                   Regulatory_Bodies_Responsible__c,
                   biohazards_are_associated_Biological__c,
                   Project_will_any_hospital_clinical_facil__c,
                   Name_Address_of_Hospital_clinical__c,
                   Require_Consent_from_study_population__c,
                   (SELECT Id, User_Document_Name__c, Document_Link__c
                    FROM User_Documents__r
                    ORDER BY CreatedDate DESC)
            FROM Human__c
            WHERE Proposal__c = :proposalId
            ORDER BY CreatedDate ASC
            LIMIT 1
        ];

        if (humans.isEmpty()) {
            // Same default as the applicant portal: unanswered counts as Yes.
            wrapper.hasHumanElement = String.isBlank(flag) || flag == 'Yes';
            return wrapper;
        }

        Human__c human = humans[0];
        wrapper.hasDetails = true;
        wrapper.hasHumanElement = flag != null ? flag == 'Yes' : true;

        Set<String> involves = new Set<String>();
        if (String.isNotBlank(human.My_Project_Involve__c)) {
            for (String value : human.My_Project_Involve__c.split(';')) {
                involves.add(value.trim().toLowerCase());
            }
        }
        wrapper.involvesHumanParticipants = involves.contains('human participants');
        wrapper.involvesStemCells = involves.contains('experiments with human stem cells');
        wrapper.involvesPersonalData = involves.contains('personal data');
        wrapper.involvesBiologicalSamples = involves.contains('biological samples');

        wrapper.sampleSize = human.Size_cal_including_statiscal_analysis__c;
        wrapper.populationChars = human.Study_Population_Characteristics__c;
        wrapper.eligibility = human.Eligibility_criteria__c;
        wrapper.ageMin = human.Age_Minimum__c;
        wrapper.ageMax = human.Age_Maximum__c;
        wrapper.recruitment = human.Retention_and_retention_plan__c;
        wrapper.timeline = human.Timeline__c;
        wrapper.humanRegulatory = human.HumaRegulatory_bodies_for_ethical_review__c;

        wrapper.stemCellSource = human.Details_of_stem_Cell_experiment_nature__c;
        wrapper.stemCellRegulatory = human.regulatory_bodies_human_stem_cells__c;
        wrapper.stemCellBiohazards = human.Biohazards_SafetyPrecaution__c;
        wrapper.stemCellWaste = human.What_is_Protocol_for_waste_management__c;

        wrapper.personalDataSource = human.Details_of_source_of_personal_data__c;
        wrapper.personalDataRegulatory = human.PersonalRegulatorybodiesethicalreview__c;
        wrapper.personalDataPrivacy = human.Measure_taken_to_protect_privacy_rights__c;

        wrapper.biologicalSamplesSource = human.Biological_samples_nature_of_experimnt__c;
        wrapper.biologicalSamplesRegulatory = human.Regulatory_Bodies_Responsible__c;
        wrapper.biologicalSamplesBiohazards = human.biohazards_are_associated_Biological__c;

        wrapper.hospitalOption = human.Project_will_any_hospital_clinical_facil__c;
        wrapper.hospitalDetails = human.Name_Address_of_Hospital_clinical__c;
        wrapper.requiresConsent = human.Require_Consent_from_study_population__c == true;

        // Newest upload per document type wins, as in the applicant portal.
        for (User_Documents__c doc : human.User_Documents__r) {
            AttachmentWrapper attachment = new AttachmentWrapper();
            attachment.recordId = doc.Id;
            attachment.url = doc.Document_Link__c;
            attachment.name = attachmentDisplayName(null, doc.Document_Link__c);
            if (doc.User_Document_Name__c == CONSENT_DOCUMENT_NAME && wrapper.consentDocument == null) {
                wrapper.consentDocument = attachment;
            } else if (doc.User_Document_Name__c == COLLABORATOR_DOCUMENT_NAME && wrapper.collaboratorLetter == null) {
                wrapper.collaboratorLetter = attachment;
            }
        }
        return wrapper;
    }

    /* ================================================================
       CCG (Catalytic Collaborative Grants) specific sections:
       Research Proposal, Collaborative Engagement, Output & Dissemination,
       Milestones risk mitigation and Attachments. Field mappings mirror
       reactproject/src/pages/schemes/CCG and the shared collaborative schemas.
       ================================================================ */

    // CDG (Career Development Grants) uses the same sections and fields as CCG; only the S3 folder
    // prefix and the saved document titles differ (cdg-* / "CDG ..."), so both are matched here.
    private static Boolean inSchemeFolder(String url, String suffix) {
        return url.contains('/ccg-' + suffix + '/') || url.contains('/cdg-' + suffix + '/');
    }

    private static Boolean hasSchemeTitle(String name, String suffix) {
        return name == 'CCG Final: ' + suffix || name == 'CDG Final: ' + suffix;
    }

    private static final String PI_SALARY_LETTER_TITLE = 'PI Salary: Host institution support letter';
    private static final String PI_SALARY_LETTER_FOLDER = '/pi-salary-support/';

    public class CcgResearchProposalWrapper {
        @AuraEnabled public String background;
        @AuraEnabled public String aims;
        @AuraEnabled public String researchPlan;
        @AuraEnabled public String studyElements;
        @AuraEnabled public String expectedOutcomes;
        @AuraEnabled public String fundingTransition;
        @AuraEnabled public List<AttachmentWrapper> schematic = new List<AttachmentWrapper>();
        @AuraEnabled public List<AttachmentWrapper> proofOfConcept = new List<AttachmentWrapper>();
        @AuraEnabled public List<AttachmentWrapper> figures = new List<AttachmentWrapper>();
    }

    @AuraEnabled
    public static CcgResearchProposalWrapper getCcgResearchProposal(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        Proposal__c proposal = [
            SELECT Id,
                   Background_And_Rationale__c,
                   Aims_and_Hypotheses__c,
                   Research_Plan__c,
                   Study_elements_as_applicable__c,
                   Impact__c,
                   Funding_Transition_Plan__c,
                   (SELECT Id, User_Document_Name__c, Document_Link__c
                    FROM User_Documents__r
                    WHERE Stages__c = 'Full'
                    ORDER BY CreatedDate ASC)
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        CcgResearchProposalWrapper wrapper = new CcgResearchProposalWrapper();
        wrapper.background = proposal.Background_And_Rationale__c;
        wrapper.aims = proposal.Aims_and_Hypotheses__c;
        wrapper.researchPlan = proposal.Research_Plan__c;
        wrapper.studyElements = proposal.Study_elements_as_applicable__c;
        wrapper.expectedOutcomes = proposal.Impact__c;
        wrapper.fundingTransition = proposal.Funding_Transition_Plan__c;
        for (User_Documents__c doc : proposal.User_Documents__r) {
            String url = doc.Document_Link__c;
            if (String.isBlank(url)) {
                continue;
            }
            AttachmentWrapper attachment = new AttachmentWrapper();
            attachment.recordId = doc.Id;
            attachment.url = url;
            attachment.name = attachmentDisplayName(doc.User_Document_Name__c, url);
            if (inSchemeFolder(url, 'research-schematic')) {
                wrapper.schematic.add(attachment);
            } else if (inSchemeFolder(url, 'research-proof')) {
                wrapper.proofOfConcept.add(attachment);
            } else if (inSchemeFolder(url, 'research-figures')) {
                wrapper.figures.add(attachment);
            }
        }
        return wrapper;
    }

    public class CollaborativeEngagementWrapper {
        @AuraEnabled public String structure;
        @AuraEnabled public String coordination;
        @AuraEnabled public String expertise;
        @AuraEnabled public String resources;
        @AuraEnabled public String timeCommitment;
    }

    @AuraEnabled
    public static CollaborativeEngagementWrapper getCollaborativeEngagement(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        Proposal__c proposal = [
            SELECT Collaboration__c,
                   Team_Structure_Management__c,
                   Co_Investigator_Expertise__c,
                   Collaborative_Resource_Sharing__c,
                   Investigator_Time_Commitment__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        CollaborativeEngagementWrapper wrapper = new CollaborativeEngagementWrapper();
        wrapper.structure = proposal.Collaboration__c;
        wrapper.coordination = proposal.Team_Structure_Management__c;
        wrapper.expertise = proposal.Co_Investigator_Expertise__c;
        wrapper.resources = proposal.Collaborative_Resource_Sharing__c;
        wrapper.timeCommitment = proposal.Investigator_Time_Commitment__c;
        return wrapper;
    }

    public class OutputDisseminationWrapper {
        @AuraEnabled public String publications;
        @AuraEnabled public String conferences;
        @AuraEnabled public String policy;
        @AuraEnabled public String strategicImpact;
        @AuraEnabled public String society;
    }

    @AuraEnabled
    public static OutputDisseminationWrapper getOutputDissemination(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        Proposal__c proposal = [
            SELECT Projection_of_publications__c,
                   Conferences_Academic_Presentations__c,
                   Policy_Practice_Engagement__c,
                   Intellectual_Property_Commercial__c,
                   Dissemination_Knowledge_Society__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        OutputDisseminationWrapper wrapper = new OutputDisseminationWrapper();
        wrapper.publications = proposal.Projection_of_publications__c;
        wrapper.conferences = proposal.Conferences_Academic_Presentations__c;
        wrapper.policy = proposal.Policy_Practice_Engagement__c;
        wrapper.strategicImpact = proposal.Intellectual_Property_Commercial__c;
        wrapper.society = proposal.Dissemination_Knowledge_Society__c;
        return wrapper;
    }

    // "c. Risk Mitigation and Alternative Strategies" under Milestones & Gantt (CCG only).
    @AuraEnabled
    public static String getRiskMitigation(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        return [SELECT Risks_Mitigation__c FROM Proposal__c WHERE Id = :proposalId LIMIT 1].Risks_Mitigation__c;
    }

    public class PiSalaryLetterWrapper {
        @AuraEnabled public Id associationId;
        @AuraEnabled public String name;
        @AuraEnabled public String institution;
        @AuraEnabled public Boolean required = false; // salary requested inside the grant duration
        @AuraEnabled public List<AttachmentWrapper> letters = new List<AttachmentWrapper>();
    }

    public class CcgAttachmentsWrapper {
        @AuraEnabled public List<AttachmentWrapper> fellowshipAward = new List<AttachmentWrapper>(); // CDG only
        @AuraEnabled public List<AttachmentWrapper> collaborator = new List<AttachmentWrapper>();
        @AuraEnabled public List<AttachmentWrapper> consent = new List<AttachmentWrapper>();
        @AuraEnabled public List<PiSalaryLetterWrapper> salaryLetters = new List<PiSalaryLetterWrapper>();
        @AuraEnabled public List<AttachmentWrapper> legacySalaryLetters = new List<AttachmentWrapper>();
    }

    @AuraEnabled
    public static CcgAttachmentsWrapper getCcgAttachments(Id proposalId) {
        assertCollaborativeProposal(proposalId);

        Integer yearCount = 5;
        Proposal__c schemeInfo = [
            SELECT Yearly_Scheme__r.Scheme_Items__r.Duration__c
            FROM Proposal__c
            WHERE Id = :proposalId
            LIMIT 1
        ];
        if (schemeInfo.Yearly_Scheme__r != null && schemeInfo.Yearly_Scheme__r.Scheme_Items__r != null
            && schemeInfo.Yearly_Scheme__r.Scheme_Items__r.Duration__c != null) {
            Integer duration = Integer.valueOf(schemeInfo.Yearly_Scheme__r.Scheme_Items__r.Duration__c);
            if (duration >= 1 && duration <= 5) {
                yearCount = duration;
            }
        }

        List<Applicant_Proposal_Association__c> team = loadTeamAssociations(proposalId);
        Set<Id> associationIds = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : team) {
            associationIds.add(apa.Id);
        }

        CcgAttachmentsWrapper wrapper = new CcgAttachmentsWrapper();
        Map<Id, List<AttachmentWrapper>> lettersByAssociation = new Map<Id, List<AttachmentWrapper>>();
        for (User_Documents__c doc : [
            SELECT Id, User_Document_Name__c, Document_Link__c, Applicant_Proposal_Association__c
            FROM User_Documents__c
            WHERE (Proposal__c = :proposalId OR Applicant_Proposal_Association__c IN :associationIds)
            AND Stages__c = 'Full'
            ORDER BY CreatedDate ASC
        ]) {
            String url = doc.Document_Link__c;
            if (String.isBlank(url)) {
                continue;
            }
            String name = doc.User_Document_Name__c;
            AttachmentWrapper attachment = new AttachmentWrapper();
            attachment.recordId = doc.Id;
            attachment.url = url;
            attachment.name = attachmentDisplayName(null, url);
            if (name == 'CDG Final: Mentored Postdoctoral Fellowship award letter'
                || url.contains('/cdg-final-fellowship-award/')) {
                wrapper.fellowshipAward.add(attachment);
            } else if (hasSchemeTitle(name, 'Collaborator support letter') || inSchemeFolder(url, 'final-collaborator')) {
                wrapper.collaborator.add(attachment);
            } else if (hasSchemeTitle(name, 'Draft informed consent form') || inSchemeFolder(url, 'final-consent')) {
                wrapper.consent.add(attachment);
            } else if (name == PI_SALARY_LETTER_TITLE || url.contains(PI_SALARY_LETTER_FOLDER)) {
                if (doc.Applicant_Proposal_Association__c != null) {
                    if (!lettersByAssociation.containsKey(doc.Applicant_Proposal_Association__c)) {
                        lettersByAssociation.put(doc.Applicant_Proposal_Association__c, new List<AttachmentWrapper>());
                    }
                    lettersByAssociation.get(doc.Applicant_Proposal_Association__c).add(attachment);
                } else {
                    wrapper.legacySalaryLetters.add(attachment);
                }
            } else if (hasSchemeTitle(name, 'Host institution salary support letter')) {
                wrapper.legacySalaryLetters.add(attachment);
            }
        }

        // One panel per PI who requests salary inside the grant duration, or who already has a letter.
        for (Applicant_Proposal_Association__c apa : [
            SELECT Id, Contact__r.Name, Contact__r.Account.Name,
                   Personal_Salary_Year1__c, Personal_Salary_Year2__c, Personal_Salary_Year3__c,
                   Personal_Salary_Year4__c, Personal_Salary_Year5__c
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND Type__c = 'Applicant'
            AND Contact__c != NULL
            ORDER BY CreatedDate ASC
        ]) {
            List<Decimal> salaries = yearValues(apa, 'Personal_Salary_Year{n}__c');
            Boolean requiresLetter = false;
            for (Integer i = 0; i < yearCount; i++) {
                if (salaries[i] != null && salaries[i] > 0) {
                    requiresLetter = true;
                }
            }
            List<AttachmentWrapper> letters = lettersByAssociation.get(apa.Id);
            if (!requiresLetter && (letters == null || letters.isEmpty())) {
                continue;
            }
            PiSalaryLetterWrapper pi = new PiSalaryLetterWrapper();
            pi.associationId = apa.Id;
            pi.name = apa.Contact__r.Name;
            pi.institution = apa.Contact__r.Account != null ? apa.Contact__r.Account.Name : null;
            pi.required = requiresLetter;
            if (letters != null) {
                pi.letters = letters;
            }
            wrapper.salaryLetters.add(pi);
        }
        return wrapper;
    }

    /* ================================================================
       5. MILESTONES & GANTT
       ================================================================ */

    public class MilestoneWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String milestone;
        @AuraEnabled public String deliverable; // rich text (HTML)
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public String location;
    }

    // Same rows, in the same order, that feed the applicant portal's milestone
    // table and Gantt chart (Project_Milestone__c, oldest first).
    @AuraEnabled
    public static List<MilestoneWrapper> getMilestones(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        List<MilestoneWrapper> milestones = new List<MilestoneWrapper>();
        for (Project_Milestone__c row : [
            SELECT Id,
                   Milestone__c,
                   Deliverables_mapped_to_the_objective__c,
                   Start_Date__c,
                   End_Date__c,
                   Location_Expected_to_Deliver_Milestone__c
            FROM Project_Milestone__c
            WHERE Proposal__c = :proposalId
            ORDER BY CreatedDate ASC
        ]) {
            MilestoneWrapper milestone = new MilestoneWrapper();
            milestone.recordId = row.Id;
            milestone.milestone = row.Milestone__c;
            milestone.deliverable = row.Deliverables_mapped_to_the_objective__c;
            milestone.startDate = row.Start_Date__c;
            milestone.endDate = row.End_Date__c;
            milestone.location = row.Location_Expected_to_Deliver_Milestone__c;
            milestones.add(milestone);
        }
        return milestones;
    }

    /* ================================================================
       3. RESEARCH TEAM / 4. INVESTIGATOR PROFILES & CV
       ================================================================ */

    public class WorkRowWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public Date fromDate;
        @AuraEnabled public Date toDate;
        @AuraEnabled public String position;
        @AuraEnabled public String organisation;
        @AuraEnabled public String reportingTo;
        @AuraEnabled public Boolean currentlyWorking;
    }

    public class PublicationRowWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String title;
        @AuraEnabled public String authorNames;
        @AuraEnabled public String applicantRole;
        @AuraEnabled public String journalName;
        @AuraEnabled public Date dateOfPublication;
        @AuraEnabled public Decimal citations;
        @AuraEnabled public String pmidDoiUrl;
    }

    public class PatentRowWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String title;
        @AuraEnabled public String patentNumber;
        @AuraEnabled public String inventors;
        @AuraEnabled public Date filingDate;
        @AuraEnabled public Date grantedDate;
        @AuraEnabled public String agency;
        @AuraEnabled public String status;
    }

    public class GrantRowWrapper {
        @AuraEnabled public Id recordId;
        @AuraEnabled public String source;
        @AuraEnabled public String projectTitle;
        @AuraEnabled public Date startDate;
        @AuraEnabled public Date endDate;
        @AuraEnabled public Decimal amount;
        @AuraEnabled public String currencyCode;
        @AuraEnabled public String role;
    }

    public class TeamMemberWrapper {
        @AuraEnabled public Id associationId;
        @AuraEnabled public Id contactId;
        @AuraEnabled public String name;
        @AuraEnabled public String email;
        @AuraEnabled public String institution;
        @AuraEnabled public String country;
        @AuraEnabled public String piRole;
        @AuraEnabled public String role; // lead | pi | unassigned
        @AuraEnabled public String declarationStatus;
        // CV details - only populated by getInvestigatorProfiles.
        @AuraEnabled public String cvStatus;
        @AuraEnabled public Boolean noPatents;
        @AuraEnabled public String experience;
        @AuraEnabled public String orcid;
        @AuraEnabled public String scholar;
        @AuraEnabled public String salarySupport;
        @AuraEnabled public String otherAffiliations;
        @AuraEnabled public List<WorkRowWrapper> work = new List<WorkRowWrapper>();
        @AuraEnabled public List<PublicationRowWrapper> publications = new List<PublicationRowWrapper>();
        @AuraEnabled public List<PatentRowWrapper> patents = new List<PatentRowWrapper>();
        @AuraEnabled public List<GrantRowWrapper> grants = new List<GrantRowWrapper>();
    }

    private static List<Applicant_Proposal_Association__c> loadTeamAssociations(Id proposalId) {
        return [
            SELECT Id,
                   Contact__c,
                   PI_Role__c,
                   Declaration_Status__c,
                   CV_Completed__c,
                   No_Patents_or_Patent_Applications__c,
                   Research_Experience__c,
                   Personal_Salary_Support__c,
                   Other_Affiliations__c,
                   Contact__r.Name,
                   Contact__r.Email,
                   Contact__r.ORCID_ID__c,
                   Contact__r.Google_Scholar_Profile__c,
                   Contact__r.Account.Name,
                   Contact__r.Account.BillingCountry
            FROM Applicant_Proposal_Association__c
            WHERE Proposal__c = :proposalId
            AND Type__c = 'Applicant'
            AND Contact__c != NULL
            ORDER BY CreatedDate ASC
        ];
    }

    private static TeamMemberWrapper toTeamMember(Applicant_Proposal_Association__c apa) {
        TeamMemberWrapper member = new TeamMemberWrapper();
        member.associationId = apa.Id;
        member.contactId = apa.Contact__c;
        member.name = apa.Contact__r.Name;
        member.email = apa.Contact__r.Email;
        if (apa.Contact__r.Account != null) {
            member.institution = apa.Contact__r.Account.Name;
            member.country = apa.Contact__r.Account.BillingCountry;
        }
        member.piRole = apa.PI_Role__c;
        member.role = apa.PI_Role__c == 'Team Lead PI' ? 'lead' : (CollaborativeRoles.isMember(apa.PI_Role__c) ? 'pi' : 'unassigned');
        member.declarationStatus = apa.Declaration_Status__c == 'Complete' ? 'Complete' : 'Pending';
        return member;
    }

    // Serves both the Research Team and Investigator Profiles / CV sections.
    // Applicant rows are the application's own CV snapshot. When an investigator has
    // none for a table, the applicant portal falls back to their reusable Contact-level
    // rows (same Contact, not tied to any application), so staff see the same data.
    @AuraEnabled
    public static List<TeamMemberWrapper> getInvestigatorProfiles(Id proposalId) {
        assertCollaborativeProposal(proposalId);
        List<Applicant_Proposal_Association__c> associations = loadTeamAssociations(proposalId);

        Set<Id> associationIds = new Set<Id>();
        Set<Id> contactIds = new Set<Id>();
        for (Applicant_Proposal_Association__c apa : associations) {
            associationIds.add(apa.Id);
            contactIds.add(apa.Contact__c);
        }

        Map<Id, List<WorkRowWrapper>> workByApa = new Map<Id, List<WorkRowWrapper>>();
        Map<Id, List<WorkRowWrapper>> workByContact = new Map<Id, List<WorkRowWrapper>>();
        for (Employment_Details__c row : [
            SELECT Id, Applicant_Proposal_Association__c, Contact__c, Start_Date__c, End_Date__c,
                   Position__c, Organisation__c, Reporting_To__c, I_am_currently_working_here__c
            FROM Employment_Details__c
            WHERE Applicant_Proposal_Association__c IN :associationIds
               OR (Contact__c IN :contactIds AND Applicant_Proposal_Association__c = NULL)
            ORDER BY CreatedDate ASC
        ]) {
            WorkRowWrapper work = new WorkRowWrapper();
            work.recordId = row.Id;
            work.fromDate = row.Start_Date__c;
            work.toDate = row.End_Date__c;
            work.position = row.Position__c;
            work.organisation = row.Organisation__c;
            work.reportingTo = row.Reporting_To__c;
            work.currentlyWorking = row.I_am_currently_working_here__c == true;
            if (row.Applicant_Proposal_Association__c != null) {
                addToMap(workByApa, row.Applicant_Proposal_Association__c, work);
            } else {
                addToMap(workByContact, row.Contact__c, work);
            }
        }

        Map<Id, List<PublicationRowWrapper>> pubsByApa = new Map<Id, List<PublicationRowWrapper>>();
        Map<Id, List<PublicationRowWrapper>> pubsByContact = new Map<Id, List<PublicationRowWrapper>>();
        for (Publications__c row : [
            SELECT Id, Applicant_Proposal_Association__c, Contact__c, Title__c, Author_Names__c,
                   Applicant_Role__c, Journal_Name__c, Date_of_Publication__c, Number_of_citations_at_present__c, PMID_DOI_URL__c
            FROM Publications__c
            WHERE Applicant_Proposal_Association__c IN :associationIds
               OR (Contact__c IN :contactIds AND Applicant_Proposal_Association__c = NULL)
            ORDER BY CreatedDate ASC
        ]) {
            PublicationRowWrapper pub = new PublicationRowWrapper();
            pub.recordId = row.Id;
            pub.title = row.Title__c;
            pub.authorNames = row.Author_Names__c;
            pub.applicantRole = row.Applicant_Role__c;
            pub.journalName = row.Journal_Name__c;
            pub.dateOfPublication = row.Date_of_Publication__c;
            pub.citations = row.Number_of_citations_at_present__c;
            pub.pmidDoiUrl = row.PMID_DOI_URL__c;
            if (row.Applicant_Proposal_Association__c != null) {
                addToMap(pubsByApa, row.Applicant_Proposal_Association__c, pub);
            } else {
                addToMap(pubsByContact, row.Contact__c, pub);
            }
        }

        Map<Id, List<PatentRowWrapper>> patentsByApa = new Map<Id, List<PatentRowWrapper>>();
        Map<Id, List<PatentRowWrapper>> patentsByContact = new Map<Id, List<PatentRowWrapper>>();
        for (Patents__c row : [
            SELECT Id, Applicant_Proposal_Association__c, Contact__c, Title__c, Patent_Number__c,
                   Inventors__c, Filing_Granted_Date__c, Granted_Date__c, Granting_Agency_Country__c, Status__c
            FROM Patents__c
            WHERE Applicant_Proposal_Association__c IN :associationIds
               OR (Contact__c IN :contactIds AND Applicant_Proposal_Association__c = NULL)
            ORDER BY CreatedDate ASC
        ]) {
            PatentRowWrapper patent = new PatentRowWrapper();
            patent.recordId = row.Id;
            patent.title = row.Title__c;
            patent.patentNumber = row.Patent_Number__c;
            patent.inventors = row.Inventors__c;
            patent.filingDate = row.Filing_Granted_Date__c;
            patent.grantedDate = row.Granted_Date__c;
            patent.agency = row.Granting_Agency_Country__c;
            patent.status = row.Status__c;
            if (row.Applicant_Proposal_Association__c != null) {
                addToMap(patentsByApa, row.Applicant_Proposal_Association__c, patent);
            } else {
                addToMap(patentsByContact, row.Contact__c, patent);
            }
        }

        Map<Id, List<GrantRowWrapper>> grantsByApa = new Map<Id, List<GrantRowWrapper>>();
        Map<Id, List<GrantRowWrapper>> grantsByContact = new Map<Id, List<GrantRowWrapper>>();
        for (Existing_Grants__c row : [
            SELECT Id, Applicant_Proposal_Association__c, Contact__c, Funding_Agency__c, Title__c,
                   Start_Date__c, End_Date__c, Total_Award_Amount__c, Currency__c, Role_in_the_Project__c
            FROM Existing_Grants__c
            WHERE Applicant_Proposal_Association__c IN :associationIds
               OR (Contact__c IN :contactIds AND Applicant_Proposal_Association__c = NULL)
            ORDER BY CreatedDate ASC
        ]) {
            GrantRowWrapper grant = new GrantRowWrapper();
            grant.recordId = row.Id;
            grant.source = row.Funding_Agency__c;
            grant.projectTitle = row.Title__c;
            grant.startDate = row.Start_Date__c;
            grant.endDate = row.End_Date__c;
            grant.amount = row.Total_Award_Amount__c;
            grant.currencyCode = row.Currency__c;
            grant.role = row.Role_in_the_Project__c;
            if (row.Applicant_Proposal_Association__c != null) {
                addToMap(grantsByApa, row.Applicant_Proposal_Association__c, grant);
            } else {
                addToMap(grantsByContact, row.Contact__c, grant);
            }
        }

        List<TeamMemberWrapper> members = new List<TeamMemberWrapper>();
        for (Applicant_Proposal_Association__c apa : associations) {
            TeamMemberWrapper member = toTeamMember(apa);
            member.noPatents = apa.No_Patents_or_Patent_Applications__c == true;
            member.experience = apa.Research_Experience__c;
            member.salarySupport = apa.Personal_Salary_Support__c;
            member.otherAffiliations = apa.Other_Affiliations__c;
            member.orcid = apa.Contact__r.ORCID_ID__c;
            member.scholar = apa.Contact__r.Google_Scholar_Profile__c;

            member.work = pickRows(workByApa.get(apa.Id), workByContact.get(apa.Contact__c));
            member.publications = pickRows(pubsByApa.get(apa.Id), pubsByContact.get(apa.Contact__c));
            member.patents = pickRows(patentsByApa.get(apa.Id), patentsByContact.get(apa.Contact__c));
            member.grants = pickRows(grantsByApa.get(apa.Id), grantsByContact.get(apa.Contact__c));

            Boolean hasSavedCv = String.isNotBlank(apa.Research_Experience__c)
                || String.isNotBlank(apa.Personal_Salary_Support__c)
                || String.isNotBlank(apa.Other_Affiliations__c)
                || member.noPatents
                || workByApa.containsKey(apa.Id)
                || pubsByApa.containsKey(apa.Id)
                || patentsByApa.containsKey(apa.Id)
                || grantsByApa.containsKey(apa.Id);
            member.cvStatus = apa.CV_Completed__c == true ? 'Complete' : (hasSavedCv ? 'In Progress' : 'Not Started');
            members.add(member);
        }
        return members;
    }

    private static void addToMap(Map<Id, List<WorkRowWrapper>> target, Id key, WorkRowWrapper value) {
        if (!target.containsKey(key)) {
            target.put(key, new List<WorkRowWrapper>());
        }
        target.get(key).add(value);
    }

    private static void addToMap(Map<Id, List<PublicationRowWrapper>> target, Id key, PublicationRowWrapper value) {
        if (!target.containsKey(key)) {
            target.put(key, new List<PublicationRowWrapper>());
        }
        target.get(key).add(value);
    }

    private static void addToMap(Map<Id, List<PatentRowWrapper>> target, Id key, PatentRowWrapper value) {
        if (!target.containsKey(key)) {
            target.put(key, new List<PatentRowWrapper>());
        }
        target.get(key).add(value);
    }

    private static void addToMap(Map<Id, List<GrantRowWrapper>> target, Id key, GrantRowWrapper value) {
        if (!target.containsKey(key)) {
            target.put(key, new List<GrantRowWrapper>());
        }
        target.get(key).add(value);
    }

    private static List<WorkRowWrapper> pickRows(List<WorkRowWrapper> applicationRows, List<WorkRowWrapper> contactRows) {
        return applicationRows != null ? applicationRows : (contactRows != null ? contactRows : new List<WorkRowWrapper>());
    }

    private static List<PublicationRowWrapper> pickRows(List<PublicationRowWrapper> applicationRows, List<PublicationRowWrapper> contactRows) {
        return applicationRows != null ? applicationRows : (contactRows != null ? contactRows : new List<PublicationRowWrapper>());
    }

    private static List<PatentRowWrapper> pickRows(List<PatentRowWrapper> applicationRows, List<PatentRowWrapper> contactRows) {
        return applicationRows != null ? applicationRows : (contactRows != null ? contactRows : new List<PatentRowWrapper>());
    }

    private static List<GrantRowWrapper> pickRows(List<GrantRowWrapper> applicationRows, List<GrantRowWrapper> contactRows) {
        return applicationRows != null ? applicationRows : (contactRows != null ? contactRows : new List<GrantRowWrapper>());
    }
}