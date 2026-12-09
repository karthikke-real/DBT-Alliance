/*global with sharing class WrapperClassData {

    global class ProfileDetailsWrapper{
        public String contactId;
        public String title;
        public String firstName;
        public String lastName;
        public String mobileNumber;
        public String email;
        public Date dob;
        
        public String currentOrg;	// Account
        public String designationRole;
        public String department;

        public String qualifyingDegree;
        public Date qualifyingDegreeVivaDate;
        public Integer durationOfResearchExperienceAfterQualifyingVivaDate_Years;
        public Integer durationOfResearchExperienceAfterQualifyingVivaDate_Months;
        public Date nonResearchCareerBreak_From;
        public Date nonResearchCareerBreak_To;
        public String nonReserchCareerBreak_Explaination;
        public String orcidID;
        public String googleScholarProfileLink;
    }

    global class CareerBreakDetailsWrapper {
        public String careerBreakId;
        public String contact;
        public Date startDate;
        public Date endDate;
        public String gap;
        public String explanation;
    }
    
    global class EducationDetailsWrapper {
        public String educationId;
        public String qualification;
        public String subject;
        public String country;
        public String institution;
        public String grade;
        public String supervisor;
        public String thesisDissertationTitle;
        public Date endDate;
        public Date startDate;
        public Date likelyDateOfCompletion;
        public String pursuingHigherDegree;
        public String researchSummaryDuringHighestDegree;
        public String specifyOtherDegree;
        public String specifyThePursuingDegree;
        public String specifyTheUniversity;
        public String titleOfThesisDissertation;
        public String university;
       
    }

    global class EmploymentDetailsWrapper {
        public String employmentId;
        public String organisation;
        public String position;
        public Date startDate;
        public Date endDate;
        public String description;
        public Boolean isCurrentlyWorking;
        public String reportingTo;
    }

    global class AchievementsDetailsWrapper {
        public String achievementId;
        public String name;
        public String anyOtherAchievements;
        public String applicantProposalAssociation;
        public String contact;
        public String achievementTitle;
        public String organization;
        public String year;
        public String description;
    }

    global class PublicationsDetailsWrapper {
        public String publicationId;
        public String name;
        public String applicantProposalAssociation;
        public Decimal srNo;
        public String title;
        public String journalName;
        public Date dateOfPublication;
        public String authorNames;
        public String applicantRole;
        public Decimal numberOfCitationsAtPresent;
        public String pmidDoiUrl;
    }

    global class PatentsDetailsWrapper {
        public String patentId;
        public String name;
        public String applicantProposalAssociation;
        public String contact;
        public String title;
        public String inventors;
        public String patentNumber;
        public String grantingAgencyCountry;
        public Date filing_granted_date;
        public Date granted_date;
        public String status;
    }

    global class ExistingGrantsDetailsWrapper {
        public String existingGrantId;
        public String name;
        public String applicantProposalAssociation;
        public String contact;
        public String title;
        public String roleOfApplicant;
        public Integer durationInMonths;
        public String fundingAgency;

        public Date startDate;
        public Date endDate;
        public Decimal totalAwardAmount;
        public String currencyCode;
        public String type;
        public String otherCurrency;
        public String abstractsOfOngoingGrantsFellowship;
    }
}*/




global with sharing class WrapperClassData {

    global class ProfileDetailsWrapper{
        public String contactId;
        public String title;
        public String firstName;
        public String lastName;
        public String mobileNumber;
        public String email;
        public Date dob;
        
        public String currentOrg;	// Account
        public String designationRole;
        public String department;

        public String qualifyingDegree;
        public Date qualifyingDegreeVivaDate;
        public Integer durationOfResearchExperienceAfterQualifyingVivaDate_Years;
        public Integer durationOfResearchExperienceAfterQualifyingVivaDate_Months;
        public String orcidID;
        public String googleScholarProfileLink;
        public Boolean hostPortalSwitch;
        
        public Boolean isSponsor;
        public Boolean isSupervisor;
    }
    
    global class EducationDetailsWrapper {
        public String educationId;
        public String qualification;
        public String subject;
        public String country;
        public String institution;
        public String grade;
        public String supervisor;
        public String thesisDissertationTitle;
        public Date endDate;
        public Date startDate;
        public Date likelyDateOfCompletion;
        public String pursuingHigherDegree;
        public String researchSummaryDuringHighestDegree;
        public String specifyOtherDegree;
        public String specifyThePursuingDegree;
        public String specifyTheUniversity;
        public String titleOfThesisDissertation;
        public String university;
       
    }

    global class EmploymentDetailsWrapper {
        public String employmentId;
        public String organisation;
        public String position;
        public Date startDate;
        public Date endDate;
        public String description;
        public Boolean isCurrentlyWorking;
        public String reportingTo;
    }

    global class AchievementsDetailsWrapper {
        public String achievementId;
        public String name;
        public String anyOtherAchievements;
        public String applicantProposalAssociation;
        public String contact;
        public String achievementTitle;
        public String organization;
        public String year;
        public String description;
    }

    global class PublicationsDetailsWrapper {
        public String publicationId;
        public String name;
        public String applicantProposalAssociation;
        public Decimal srNo;
        public String title;
        public String journalName;
        public Date dateOfPublication;
        public String authorNames;
        public String applicantRole;
        public Decimal numberOfCitationsAtPresent;
        public String pmidDoiUrl;
    }

    global class PatentsDetailsWrapper {
        public String patentId;
        public String name;
        public String applicantProposalAssociation;
        public String contact;
        public String title;
        public String inventors;
        public String patentNumber;
        public String grantingAgencyCountry;
        public Date filing_granted_date;
        public Date granted_date;
        public String status;
    }

    global class ExistingGrantsDetailsWrapper {
        public String existingGrantId;
        public String name;
        public String applicantProposalAssociation;
        public String contact;
        public String title;
        public String roleOfApplicant;
        public Integer durationInMonths;
        public String fundingAgency;

        public Date startDate;
        public Date endDate;
        public Decimal totalAwardAmount;
        public String currencyCode;
        public String type;
        public String otherCurrency;
        public String abstractsOfOngoingGrantsFellowship;
    }

    global class CareerBreakDetailsWrapper {
        public String careerBreakId;
        public String contact;
        public Date startDate;
        public Date endDate;
        public String gap;
        public String explanation;
    }
}