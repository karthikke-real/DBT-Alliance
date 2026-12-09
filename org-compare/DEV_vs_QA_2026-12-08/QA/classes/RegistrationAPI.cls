@RestResource(urlMapping='/register')
global class RegistrationAPI {
    private class RegistrationException extends Exception {}
    @HttpPost global static RegisterResponse registerUser() {
        RegisterResponse response = new RegisterResponse();
        Savepoint checkpoint = Database.setSavepoint();
        try {
            RegisterRequest req = (RegisterRequest)JSON.deserialize(RestContext.request.requestBody.toString(), RegisterRequest.class);
            if(req == null || String.isBlank(req.email) || String.isBlank(req.uid) || req.uid == 'none' || String.isBlank(req.password) || String.isBlank(req.lastName)) throw new RegistrationException('Email, account identity, password and last name are required.');
            req.email = req.email.trim().toLowerCase();
            // Revalidate mailbox possession on the server before modifying an
            // invited Contact. A browser otpVerified flag is not proof.
            if(String.isBlank(req.registrationOtp) || !Pattern.matches('^[0-9]{6}$', req.registrationOtp)) throw new RegistrationException('Verify your email again before completing registration.');
            Decimal enteredOtp = Decimal.valueOf(req.registrationOtp);
            List<OTP_Verification__c> verifications = [SELECT Id, Valid__c, CreatedDate FROM OTP_Verification__c WHERE Email__c=:req.email AND Otp__c=:enteredOtp AND Valid__c=true LIMIT 1 FOR UPDATE];
            if(verifications.isEmpty() || verifications[0].CreatedDate < System.now().addMinutes(-15)) throw new RegistrationException('Email verification expired. Verify your email again.');
            List<Contact> existing = [SELECT Id, Firebase_UID__c, Password_Hash__c, Password__c FROM Contact WHERE Email=:req.email LIMIT 2 FOR UPDATE];
            if(existing.size()>1) throw new RegistrationException('More than one contact matches this email. Please contact the grants team.');
            if(!existing.isEmpty() && (!String.isBlank(existing[0].Firebase_UID__c) || !String.isBlank(existing[0].Password_Hash__c) || !String.isBlank(existing[0].Password__c))) throw new RegistrationException('This email already has an account. Please log in.');
            Contact con = new Contact();
            if(!existing.isEmpty()) con.Id=existing[0].Id;
            if(con.Id==null) con.Title=req.title;
            con.Title__c=req.title;
            // if(!String.isBlank(req.title)) {
            //     String normalized=req.title.replace('.','').toLowerCase();
            //     for(Schema.PicklistEntry entry:Contact.Salutation.getDescribe().getPicklistValues()) if(entry.isActive() && entry.getValue().replace('.','').toLowerCase()==normalized) {con.Salutation=entry.getValue();break;}
            // }
            con.Salutation = req.title;
            con.FirstName=req.firstName; con.LastName=req.lastName;
            con.Gender__c=req.gender; con.BirthDate=req.dob; con.Nationality__c=req.nationality;
            // Existing institution, employment, role and proposal links are preserved.
            if(con.Id==null) con.Type__c=String.isNotBlank(req.type)?req.type:'Applicant';
            // District is the authoritative value for MailingCity. City/Town
            // remains a compatibility alias in the registration response.
            con.MailingCity=req.district; con.MailingState=req.state;
            con.MailingCountry=req.country; con.MailingPostalCode=req.postalCode;
            con.Phone=req.telephoneNumber; con.MobilePhone=req.telephoneNumber; con.Email=req.email;
            con.Firebase_UID__c=req.uid;
            // Retain the current login contract; never log credentials or OTPs.
            con.Password__c=req.password;
            con.Password_Hash__c=EncodingUtil.convertToHex(Crypto.generateDigest('SHA-256',Blob.valueOf(req.password)));
            if(con.Id==null) insert con; else update con;
            update new OTP_Verification__c(Id=verifications[0].Id,Valid__c=false);
            response.success=true; response.message='Registered successfully'; response.contactId=con.Id;
        } catch(Exception error) {
            Database.rollback(checkpoint); response.success=false; response.message=error.getMessage();
        }
        return response;
    }
    public class RegisterRequest {
        public String title; public String firstName; public String lastName; public String gender;
        public Date dob; public String nationality; public String city; public String district;
        public String state; public String country; public String postalCode; public String type;
        public String telephoneNumber; public String email; public String password; public String uid;
        public String registrationOtp;
    }
    global class RegisterResponse {
        global Boolean success; global String message; global String contactId;
    }
}