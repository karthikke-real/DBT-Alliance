public class ApplicantProposalAssociationHandler {

    private static final String NOMINEE_TYPE = 'Nominee';
    private static final String NOMINEE_TEMPLATE = 'Nominee_Invitation';

    private static final String REACT_BASE_URL;
    private static final String REACT_LOGIN_URL;

    static {
        URL_s__mdt reactSiteLink = URL_s__mdt.getInstance('React_Site_Link');
        String baseUrl = (reactSiteLink != null && String.isNotBlank(reactSiteLink.URL_Value__c))
            ? reactSiteLink.URL_Value__c : '';
        if (String.isNotBlank(baseUrl) && !baseUrl.endsWith('/')) {
            baseUrl += '/';
        }
        REACT_BASE_URL = baseUrl;
        REACT_LOGIN_URL = baseUrl + 'login';
    }

    public static void copyDocumentsFromYearlyScheme(List<Applicant_Proposal_Association__c> newAPAs) {
        Set<Id> yearlySchemeIds = new Set<Id>();

        // Collect all related Yearly Scheme IDs from the newly inserted APAs
        for (Applicant_Proposal_Association__c apa : newAPAs) {
            if (apa.Yearly_Scheme__c != null) {
                yearlySchemeIds.add(apa.Yearly_Scheme__c);
            }
        }

        if (yearlySchemeIds.isEmpty()) {
            return;
        }

        // Query required Scheme Documents related to the Yearly Schemes
        // Replace Scheme_Document__c and field API names with your exact schema
        Map<Id, List<Documents__c>> schemeIdToDocsMap = new Map<Id, List<Documents__c>>();

        for (Documents__c schemeDoc : [
            SELECT Id, Name, Document_Name__c, Yearly_Scheme__c, Is_Required__c, Roles__c, Stage__c
            FROM Documents__c
            WHERE Yearly_Scheme__c IN :yearlySchemeIds
        ]) {
            if (!schemeIdToDocsMap.containsKey(schemeDoc.Yearly_Scheme__c)) {
                schemeIdToDocsMap.put(schemeDoc.Yearly_Scheme__c, new List<Documents__c>());
            }
            schemeIdToDocsMap.get(schemeDoc.Yearly_Scheme__c).add(schemeDoc);
        }

        // List to hold new Document records to be inserted
        List<User_Documents__c> docsToInsert = new List<User_Documents__c>();

        // Map and create Document records for each APA
        for (Applicant_Proposal_Association__c apa : newAPAs) {
            if (apa.Yearly_Scheme__c != null && schemeIdToDocsMap.containsKey(apa.Yearly_Scheme__c)) {
                for (Documents__c schemeDoc : schemeIdToDocsMap.get(apa.Yearly_Scheme__c)) {
                    User_Documents__c newDoc = new User_Documents__c();

                    // Field Mappings
                    newDoc.Applicant_Proposal_Association__c = apa.Id;
                    newDoc.Roles__c = schemeDoc.Roles__c;
                    newDoc.Stages__c = schemeDoc.Stage__c;
                    newDoc.User_Document_Name__c = schemeDoc.Document_Name__c;
                    newDoc.Is_Required__c = schemeDoc.Is_Required__c;

                    docsToInsert.add(newDoc);
                }
            }
        }

        // Insert new document records in bulk
        if (!docsToInsert.isEmpty()) {
            insert docsToInsert;
        }
    }

    // ---- INSERT + UPDATE: sends the Nominee invitation when Notify_through_Email__c is true ----
    //  - insert: APA created with Type__c = 'Nominee' and Notify_through_Email__c = true
    //  - update: Notify_through_Email__c flips from false/null to true (not on every save while it stays true)
    // Pass oldMap = null from the insert context.
    public static void sendNomineeInvitationEmails(
        List<Applicant_Proposal_Association__c> newAPAs,
        Map<Id, Applicant_Proposal_Association__c> oldMap
    ) {
        List<Applicant_Proposal_Association__c> eligibleAPAs = new List<Applicant_Proposal_Association__c>();
        List<Id> apaIds = new List<Id>();
        Set<Id> contactIds = new Set<Id>();

        for (Applicant_Proposal_Association__c apa : newAPAs) {
            if (apa.Type__c != NOMINEE_TYPE || apa.Contact__c == null || apa.Proposal__c == null || apa.Notify_through_Email__c != true) {
                continue;
            }

            // Update context: only when the flag has just been switched on
            if (oldMap != null) {
                Applicant_Proposal_Association__c oldApa = oldMap.get(apa.Id);
                if (oldApa != null && oldApa.Notify_through_Email__c == true) {
                    continue;
                }
            }

            eligibleAPAs.add(apa);
            apaIds.add(apa.Id);
            contactIds.add(apa.Contact__c);
        }

        if (apaIds.isEmpty()) {
            return;
        }

        Map<Id, Contact> contactMap = new Map<Id, Contact>(
            [SELECT Id, Firebase_UID__c, Email, Salutation, FirstName, LastName, Gender__c, Birthdate, Nationality__c
             FROM Contact WHERE Id IN :contactIds]
        );

        Map<Id, String> invitationLinks = new Map<Id, String>();
        for (Applicant_Proposal_Association__c apa : eligibleAPAs) {
            invitationLinks.put(apa.Id, buildNomineeInvitationLink(apa, contactMap.get(apa.Contact__c)));
        }

        System.enqueueJob(
            new EmailNotificationQueueable(
                'NOMINEE_INVITATION',
                apaIds,
                invitationLinks,
                NOMINEE_TEMPLATE
            )
        );
    }

    // ---- Verify-email link when the Contact has no Firebase_UID__c yet, otherwise login link with encoded payload ----
    private static String buildNomineeInvitationLink(Applicant_Proposal_Association__c apa, Contact con) {
        if (con == null) {
            return REACT_LOGIN_URL;
        }

        String email = con.Email == null ? '' : con.Email;

        if (String.isBlank(con.Firebase_UID__c)) {
            // The link is merged into the email through SESService, which HTML-escapes every value, so a
            // literal '&' between query params would arrive corrupted - everything goes in one ?data= param.
            Map<String, Object> verifyPayload = new Map<String, Object>{
                'contactid'   => apa.Contact__c,
                'email'       => email,
                'title'       => con.Salutation == null ? '' : con.Salutation,
                'firstname'   => con.FirstName == null ? '' : con.FirstName,
                'lastname'    => con.LastName == null ? '' : con.LastName,
                'gender'      => con.Gender__c == null ? '' : con.Gender__c,
                'dob'         => con.Birthdate == null ? '' : String.valueOf(con.Birthdate),
                'nationality' => con.Nationality__c == null ? '' : con.Nationality__c
            };
            String verifyBase64 = EncodingUtil.base64Encode(Blob.valueOf(JSON.serialize(verifyPayload)));
            return REACT_BASE_URL + 'nominee/verify-email?data=' + EncodingUtil.urlEncode(verifyBase64, 'UTF-8');
        }

        Map<String, Object> payload = new Map<String, Object>{
            'contactId' => apa.Contact__c,
            'email'     => email
        };
        String base64Payload = EncodingUtil.base64Encode(Blob.valueOf(JSON.serialize(payload)));
        return REACT_LOGIN_URL + '?data=' + EncodingUtil.urlEncode(base64Payload, 'UTF-8');
    }

}








/*
public class ApplicantProposalAssociationHandler {
    
    public static void copyDocumentsFromYearlyScheme(List<Applicant_Proposal_Association__c> newAPAs) {
        Set<Id> yearlySchemeIds = new Set<Id>();

        // Collect all related Yearly Scheme IDs from the newly inserted APAs
        for (Applicant_Proposal_Association__c apa : newAPAs) {
            if (apa.Yearly_Scheme__c != null) {
                yearlySchemeIds.add(apa.Yearly_Scheme__c);
            }
        }

        if (yearlySchemeIds.isEmpty()) {
            return;
        }

        // Query required Scheme Documents related to the Yearly Schemes
        // Replace Scheme_Document__c and field API names with your exact schema
        Map<Id, List<Documents__c>> schemeIdToDocsMap = new Map<Id, List<Documents__c>>();
        
        for (Documents__c schemeDoc : [
            SELECT Id, Name, Document_Name__c, Yearly_Scheme__c, Is_Required__c, Roles__c, Stage__c
            FROM Documents__c
            WHERE Yearly_Scheme__c IN :yearlySchemeIds
        ]) {
            if (!schemeIdToDocsMap.containsKey(schemeDoc.Yearly_Scheme__c)) {
                schemeIdToDocsMap.put(schemeDoc.Yearly_Scheme__c, new List<Documents__c>());
            }
            schemeIdToDocsMap.get(schemeDoc.Yearly_Scheme__c).add(schemeDoc);
        }

        // List to hold new Document records to be inserted
        List<User_Documents__c> docsToInsert = new List<User_Documents__c>();

        // Map and create Document records for each APA
        for (Applicant_Proposal_Association__c apa : newAPAs) {
            if (apa.Yearly_Scheme__c != null && schemeIdToDocsMap.containsKey(apa.Yearly_Scheme__c)) {
                for (Documents__c schemeDoc : schemeIdToDocsMap.get(apa.Yearly_Scheme__c)) {
                    User_Documents__c newDoc = new User_Documents__c();
                    
                    // Field Mappings
                    newDoc.Applicant_Proposal_Association__c = apa.Id;
                    newDoc.Roles__c = schemeDoc.Roles__c;
                    newDoc.Stages__c = schemeDoc.Stage__c;
                    newDoc.User_Document_Name__c = schemeDoc.Document_Name__c;
                    newDoc.Is_Required__c = schemeDoc.Is_Required__c;
                    
                    docsToInsert.add(newDoc);
                }
            }
        }

        // Insert new document records in bulk
        if (!docsToInsert.isEmpty()) {
            insert docsToInsert;
        }
    }

}*/