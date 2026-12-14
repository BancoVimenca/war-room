trigger ParticipanteTrigger on Participante__c (after delete) {
    Set<Id> accountIds = new Set<Id>();
    for (Participante__c p : Trigger.old) {
        if (p.Participante__c != null) {
            accountIds.add(p.Participante__c);
        }
    }
    if (!accountIds.isEmpty()) {
        TechnicalAccountCleanupService.cleanupUnusedTechnicalAccounts(accountIds);
    }
}
