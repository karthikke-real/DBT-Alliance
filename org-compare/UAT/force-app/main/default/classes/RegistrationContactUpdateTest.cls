@IsTest
private class RegistrationContactUpdateTest {
    private class ProviderMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {HttpResponse response=new HttpResponse();response.setStatusCode(200);response.setBody('{"MessageId":"mock-only"}');return response;}
    }
    @TestSetup static void fixtures() {
        Test.setMock(HttpCalloutMock.class,new ProviderMock());
        Account institution=new Account(Name='Registration fixture institution');insert institution;
        insert new Contact(FirstName='Invited',LastName='RegistrationFixture',Email='registration-fixture@example.invalid',AccountId=institution.Id,Position__c='Professor',Title='Existing Job Title',Type__c='Applicant');
    }
    private static RegistrationAPI.RegisterRequest requestFor(String email) {
        Test.setMock(HttpCalloutMock.class,new ProviderMock());
        OTP_Verification__c verification=new OTP_Verification__c(Email__c=email);insert verification;
        update new OTP_Verification__c(Id=verification.Id,Otp__c=123456,Valid__c=true);
        RegistrationAPI.RegisterRequest req=new RegistrationAPI.RegisterRequest();
        req.email=email;req.uid='mock-registration-uid';req.registrationOtp='123456';req.password='MockOnlyPassword9!';
        req.title='Dr';req.firstName='Completed';req.lastName='RegistrationFixture';req.gender='Male';req.dob=Date.newInstance(1985,2,12);
        req.nationality='Indian';req.city='Bengaluru';req.district='Bengaluru Urban';req.state='Karnataka';req.country='India';req.postalCode='560001';req.telephoneNumber='+919876543210';return req;
    }
    private static RegistrationAPI.RegisterResponse save(RegistrationAPI.RegisterRequest req) {
        RestContext.request=new RestRequest();RestContext.response=new RestResponse();RestContext.request.requestBody=Blob.valueOf(JSON.serialize(req));return RegistrationAPI.registerUser();
    }
    @IsTest static void existingContactUpdatedAndReadBack() {
        Contact original=[SELECT Id,AccountId,Type__c,Position__c,Title FROM Contact WHERE Email='registration-fixture@example.invalid' LIMIT 1];
        RegistrationAPI.RegisterRequest req=requestFor('registration-fixture@example.invalid');
        Test.startTest();RegistrationAPI.RegisterResponse result=save(req);Test.stopTest();
        System.assertEquals(true,result.success,'Registration should update the invited Contact: '+result.message);System.assertEquals(original.Id,result.contactId);
        Contact saved=[SELECT AccountId,Type__c,Position__c,Title,FirstName,MailingCity,MailingState,Firebase_UID__c,Phone FROM Contact WHERE Id=:original.Id];
        System.assertEquals(original.AccountId,saved.AccountId);System.assertEquals(original.Type__c,saved.Type__c);System.assertEquals(original.Position__c,saved.Position__c);System.assertEquals(original.Title,saved.Title);
        System.assertEquals('Completed',saved.FirstName);System.assertEquals(req.district,saved.MailingCity);System.assertEquals(req.state,saved.MailingState);System.assertEquals(req.uid,saved.Firebase_UID__c);System.assertEquals(req.telephoneNumber,saved.Phone);
        System.assertEquals(1,[SELECT count() FROM Contact WHERE Email=:req.email]);
        RestContext.request=new RestRequest();RestContext.request.addParameter('contactId',result.contactId);
        GetRegistrationDetailsAPI.ResponseWrapper loaded=GetRegistrationDetailsAPI.getContactDetails();System.assertEquals(true,loaded.success);System.assertEquals(req.district,loaded.contactDetailsWrapper.district);System.assertEquals(req.district,loaded.contactDetailsWrapper.city);System.assertEquals(req.state,loaded.contactDetailsWrapper.state);
        System.assertEquals(0,[SELECT count() FROM OTP_Verification__c WHERE Email__c=:req.email AND Valid__c=true]);
    }
    @IsTest static void newContactStillCreated() {
        RegistrationAPI.RegisterRequest req=requestFor('brand-new-registration@example.invalid');
        System.assertEquals(true,save(req).success);System.assertEquals(1,[SELECT count() FROM Contact WHERE Email=:req.email]);
    }
    @IsTest static void registeredContactCannotBeOverwritten() {
        Contact row=[SELECT Id FROM Contact LIMIT 1];update new Contact(Id=row.Id,Firebase_UID__c='existing-account-uid');
        RegistrationAPI.RegisterRequest req=requestFor('registration-fixture@example.invalid');System.assertEquals(false,save(req).success);
        System.assertEquals('existing-account-uid',[SELECT Firebase_UID__c FROM Contact WHERE Id=:row.Id].Firebase_UID__c);
    }
    @IsTest static void legacyAccountCannotBeOverwritten() {
        Contact row=[SELECT Id FROM Contact LIMIT 1];update new Contact(Id=row.Id,Password_Hash__c='legacy-hash');
        System.assertEquals(false,save(requestFor('registration-fixture@example.invalid')).success);
    }
    @IsTest static void missingAndInvalidVerificationRejected() {
        RegistrationAPI.RegisterRequest req=requestFor('registration-fixture@example.invalid');req.registrationOtp=null;System.assertEquals(false,save(req).success);
        req.registrationOtp='654321';System.assertEquals(false,save(req).success);System.assertEquals('Invited',[SELECT FirstName FROM Contact WHERE Email=:req.email LIMIT 1].FirstName);
    }
    @IsTest static void expiredVerificationRejected() {
        RegistrationAPI.RegisterRequest req=requestFor('registration-fixture@example.invalid');OTP_Verification__c verification=[SELECT Id FROM OTP_Verification__c WHERE Email__c=:req.email LIMIT 1];Test.setCreatedDate(verification.Id,System.now().addMinutes(-16));System.assertEquals(false,save(req).success);
    }
    @IsTest static void duplicateContactsRejected() {
        insert new Contact(LastName='DuplicateFixture',Email='registration-fixture@example.invalid');
        System.assertEquals(false,save(requestFor('registration-fixture@example.invalid')).success);
    }
    @IsTest static void failedContactUpdateDoesNotConsumeVerification() {
        RegistrationAPI.RegisterRequest req=requestFor('registration-fixture@example.invalid');req.district='x'.repeat(256);
        System.assertEquals(false,save(req).success);System.assertEquals('Invited',[SELECT FirstName FROM Contact WHERE Email=:req.email LIMIT 1].FirstName);
        System.assertEquals(1,[SELECT count() FROM OTP_Verification__c WHERE Email__c=:req.email AND Valid__c=true]);
    }
}