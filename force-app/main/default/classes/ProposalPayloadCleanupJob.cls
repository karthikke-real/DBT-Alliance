public without sharing class ProposalPayloadCleanupJob implements Queueable {
    private static final Integer MAX_ATTEMPTS = 10;
    private List<Id> dgpIds;
    private Integer attempt;
 
    public ProposalPayloadCleanupJob(List<Id> dgpIds, Integer attempt) {
        this.dgpIds = dgpIds;
        this.attempt = attempt;
    }
 
    public void execute(QueueableContext ctx) {
        List<Id> stillRunning = new List<Id>();
        Set<Id> docIds = new Set<Id>();
 
        for (DocumentGenerationProcess dgp : [
            SELECT Id, Status, TokenDataContentDocumentId
            FROM DocumentGenerationProcess
            WHERE Id IN :dgpIds
        ]) {
            if (dgp.Status == 'InProgress') {
                stillRunning.add(dgp.Id);
            } else if (dgp.TokenDataContentDocumentId != null) {
                docIds.add(dgp.TokenDataContentDocumentId);
            }
        }
 
        if (!docIds.isEmpty()) {
            delete [
                SELECT Id FROM ContentDocument
                WHERE Id IN :docIds AND Title LIKE 'Proposal_Payload_%'
            ];
        }
 
        if (!stillRunning.isEmpty() && attempt < MAX_ATTEMPTS && !Test.isRunningTest()) {
            AsyncOptions opts = new AsyncOptions();
            opts.MinimumQueueableDelayInMinutes = 1;
            System.enqueueJob(new ProposalPayloadCleanupJob(stillRunning, attempt + 1), opts);
        }
    }
}