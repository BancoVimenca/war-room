public without sharing class TechnicalAccountCleanupBatch implements Database.Batchable<SObject>, Database.Stateful {
    public Integer totalEvaluated = 0;
    public Integer totalDeleted = 0;

    public Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, Name, RecordType.DeveloperName, ACC_CIF__c
            FROM Account
            WHERE RecordType.DeveloperName = 'NoCustomer'
              AND ACC_CIF__c = null
              AND (Name LIKE 'TEMP-DOC-%' OR Name LIKE 'TEMP DOC-%')
        ]);
    }

    public void execute(Database.BatchableContext bc, List<Account> scope) {
        if (scope == null || scope.isEmpty()) {
            return;
        }
        totalEvaluated += scope.size();

        Set<Id> scopeIds = new Set<Id>();
        Set<Id> extractedLeadIds = new Set<Id>();
        for (Account acc : scope) {
            scopeIds.add(acc.Id);
            if (String.isNotBlank(acc.Name) && acc.Name.contains('DOC-')) {
                String rawId = acc.Name.substringAfter('DOC-').trim();
                if (rawId.length() >= 15 && rawId.startsWith('00Q')) {
                    try {
                        extractedLeadIds.add((Id) rawId);
                    } catch (Exception ignore) {}
                }
            }
        }

        Set<Id> convertedLeadIds = new Set<Id>();
        if (!extractedLeadIds.isEmpty()) {
            for (Lead l : [
                SELECT Id, IsConverted, ConvertedAccountId
                FROM Lead
                WHERE Id IN :extractedLeadIds
                  AND IsConverted = true
                  AND ConvertedAccountId != null
            ]) {
                convertedLeadIds.add(l.Id);
            }
        }

        if (!convertedLeadIds.isEmpty()) {
            LeadParticipantRelationSyncService.syncParticipantRelationsOnConversion(convertedLeadIds);
        }

        // Limpiar cualquier cuenta técnica restante sin referencias vivas
        TechnicalAccountCleanupService.cleanupUnusedTechnicalAccounts(scopeIds);

        Integer stillExisting = [SELECT COUNT() FROM Account WHERE Id IN :scopeIds];
        totalDeleted += (scopeIds.size() - stillExisting);
    }

    public void finish(Database.BatchableContext bc) {
        System.debug('TechnicalAccountCleanupBatch finalizado | Evaluadas=' + totalEvaluated + ' | Eliminadas=' + totalDeleted);
    }
}
