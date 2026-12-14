public without sharing class TechnicalAccountCleanupService {
    @TestVisible
    private static Boolean isRunningCleanup = false;

    public static Boolean isTechnicalName(String nameVal) {
        if (String.isBlank(nameVal)) {
            return false;
        }
        String upper = nameVal.trim().toUpperCase();
        return upper.startsWith('TEMP-DOC-') || upper.startsWith('TEMP DOC-') || upper.startsWith('[MIGRADO]');
    }

    public static Boolean isTechnicalAccount(Account acc) {
        if (acc == null) {
            return false;
        }
        if (acc.RecordType != null && acc.RecordType.DeveloperName == 'NoCustomer') {
            return true;
        }
        return isTechnicalName(acc.Name);
    }

    public static void cleanupUnusedTechnicalAccounts(Set<Id> candidateAccountIds) {
        if (isRunningCleanup || candidateAccountIds == null || candidateAccountIds.isEmpty()) {
            return;
        }
        isRunningCleanup = true;
        try {
            Map<Id, Account> techAccounts = new Map<Id, Account>();
            for (Account acc : [
                SELECT Id, Name, RecordType.DeveloperName, ACC_CIF__c
                FROM Account
                WHERE Id IN :candidateAccountIds
                  AND RecordType.DeveloperName = 'NoCustomer'
                  AND ACC_CIF__c = null
            ]) {
                if (String.isNotBlank(acc.Name) && (acc.Name.startsWith('TEMP-DOC-') || acc.Name.startsWith('TEMP DOC-'))) {
                    techAccounts.put(acc.Id, acc);
                }
            }
            if (techAccounts.isEmpty()) {
                return;
            }

            Set<Id> inUseIds = new Set<Id>();
            Set<Id> ids = techAccounts.keySet();

            for (FinServ__AccountAccountRelation__c aar : [
                SELECT FinServ__Account__c, FinServ__RelatedAccount__c
                FROM FinServ__AccountAccountRelation__c
                WHERE FinServ__Account__c IN :ids OR FinServ__RelatedAccount__c IN :ids
            ]) {
                if (ids.contains(aar.FinServ__Account__c)) inUseIds.add(aar.FinServ__Account__c);
                if (ids.contains(aar.FinServ__RelatedAccount__c)) inUseIds.add(aar.FinServ__RelatedAccount__c);
            }
            for (Participante__c p : [SELECT Participante__c FROM Participante__c WHERE Participante__c IN :ids]) {
                inUseIds.add(p.Participante__c);
            }
            for (Opportunity opp : [SELECT AccountId FROM Opportunity WHERE AccountId IN :ids]) {
                inUseIds.add(opp.AccountId);
            }
            for (Case c : [SELECT AccountId FROM Case WHERE AccountId IN :ids]) {
                inUseIds.add(c.AccountId);
            }
            for (FinServ__FinancialAccount__c fa : [SELECT FinServ__PrimaryOwner__c FROM FinServ__FinancialAccount__c WHERE FinServ__PrimaryOwner__c IN :ids]) {
                inUseIds.add(fa.FinServ__PrimaryOwner__c);
            }
            for (ResidentialLoanApplication rla : [SELECT AccountId FROM ResidentialLoanApplication WHERE AccountId IN :ids]) {
                inUseIds.add(rla.AccountId);
            }

            Set<Id> safeIds = new Set<Id>();
            for (Id accId : ids) {
                if (!inUseIds.contains(accId)) {
                    safeIds.add(accId);
                }
            }
            if (safeIds.isEmpty()) {
                return;
            }

            List<Contact> techContacts = [SELECT Id FROM Contact WHERE AccountId IN :safeIds];
            if (!techContacts.isEmpty()) {
                Database.delete(techContacts, false);
            }

            List<Account> toDelete = new List<Account>();
            for (Id accId : safeIds) {
                toDelete.add(new Account(Id = accId));
            }
            Database.DeleteResult[] results = Database.delete(toDelete, false);
            for (Database.DeleteResult dr : results) {
                if (!dr.isSuccess()) {
                    System.debug(LoggingLevel.WARN, 'TechnicalAccountCleanupService: no se pudo eliminar cuenta técnica: ' + dr.getErrors());
                }
            }
        } catch (Exception e) {
            System.debug(LoggingLevel.WARN, 'TechnicalAccountCleanupService.cleanupUnusedTechnicalAccounts error: ' + e.getMessage());
        } finally {
            isRunningCleanup = false;
        }
    }

    public static void cleanupTechnicalAccountsForConvertedLeads(Map<Id, Lead> convertedLeadsMap) {
        if (convertedLeadsMap == null || convertedLeadsMap.isEmpty()) {
            return;
        }
        Set<String> techNames = new Set<String>();
        for (Id leadId : convertedLeadsMap.keySet()) {
            techNames.add('TEMP-DOC-' + leadId);
            techNames.add('TEMP DOC-' + leadId);
        }

        Map<Id, Id> techAccToLeadId = new Map<Id, Id>();
        for (Account acc : [
            SELECT Id, Name
            FROM Account
            WHERE RecordType.DeveloperName = 'NoCustomer'
              AND ACC_CIF__c = null
              AND Name IN :techNames
        ]) {
            for (Id leadId : convertedLeadsMap.keySet()) {
                if (acc.Name != null && acc.Name.contains(String.valueOf(leadId))) {
                    techAccToLeadId.put(acc.Id, leadId);
                    break;
                }
            }
        }
        if (techAccToLeadId.isEmpty()) {
            return;
        }

        // Re-apuntar cualquier Participante__c remanente (incluyendo Leads ya convertidos) hacia ConvertedAccountId
        List<Participante__c> remainingParts = [
            SELECT Id, PAR_Candidato__c, PAR_Cliente__c, PAR_Participante_Candidato__c, Participante__c,
                   PAR_Cargo__c, PAR_Porcentaje__c, PAR_Tipo__c,
                   VFS_RepresentanteLegal__c, VFS_FirmanteAutorizado__c,
                   VFS_FirmanteConozcaCliente__c, VFS_FirmanteDeContratoAutorizado__c,
                   VFS_LimiteFirmantesContratos__c, VFS_LImiteFirmantesKYC__c
            FROM Participante__c
            WHERE Participante__c IN :techAccToLeadId.keySet()
        ];

        List<Participante__c> toInsert = new List<Participante__c>();
        List<Participante__c> toDelete = new List<Participante__c>();
        for (Participante__c p : remainingParts) {
            Id leadId = techAccToLeadId.get(p.Participante__c);
            Lead convertedLead = leadId != null ? convertedLeadsMap.get(leadId) : null;
            if (convertedLead == null || convertedLead.ConvertedAccountId == null) {
                continue;
            }
            if (p.Participante__c == convertedLead.ConvertedAccountId) {
                continue;
            }
            Participante__c cloned = p.clone(false, true, false, false);
            cloned.Participante__c = convertedLead.ConvertedAccountId;
            toInsert.add(cloned);
            toDelete.add(p);
        }

        if (!toInsert.isEmpty()) {
            Database.insert(toInsert, false);
        }
        if (!toDelete.isEmpty()) {
            Database.delete(toDelete, false);
        }

        cleanupUnusedTechnicalAccounts(techAccToLeadId.keySet());
    }
}
