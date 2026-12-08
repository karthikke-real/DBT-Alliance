/**
 * The people the finance automation talks to: the (first) active user of the 'Finance Officer' profile and the (first)
 * active user of the 'Finance Manager' profile. Only one of each is used - the oldest active user of the profile - so the
 * result is predictable. Used by ProposalAwardFinanceHandler, YearlyInstallmentFinanceHandler and the finance jobs of
 * EmailNotificationQueueable.
 */
public without sharing class FinanceTeamUsers {

    public static final String OFFICER_PROFILE = 'Finance Officer';
    public static final String MANAGER_PROFILE = 'Finance Manager';

    private static Map<String, User> cache = new Map<String, User>();

    public static User officer() {
        return forProfile(OFFICER_PROFILE);
    }

    public static User manager() {
        return forProfile(MANAGER_PROFILE);
    }

    private static User forProfile(String profileName) {
        if (!cache.containsKey(profileName)) {
            List<User> users = [
                SELECT Id, Name, FirstName, LastName, Email
                FROM User
                WHERE Profile.Name = :profileName AND IsActive = true
                ORDER BY CreatedDate, Id
                LIMIT 1
            ];
            cache.put(profileName, users.isEmpty() ? null : users[0]);
        }
        return cache.get(profileName);
    }
}