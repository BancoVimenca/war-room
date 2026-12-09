@IsTest
private class TechnicalAccountCleanupServiceTest {
    private static Id getAccountRtId(String devName) {
        return Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName().get(devName).getRecordTypeId();
    }

    private static Id getLeadRtId(String devName) {
        return Schema.SObjectType.Lead.getRecordTypeInfosByDeveloperName().get(devName).getRecordTypeId();
    }

    @IsTest
    static void testHelperDetection() {
        System.assertEquals(true, TechnicalAccountCleanupService.isTechnicalName('TEMP-DOC-00Q000000000001'));
        System.assertEquals(true, TechnicalAccountCleanupService.isTechnicalName('TEMP DOC-00Q000000000001'));
        System.assertEquals(true, TechnicalAccountCleanupService.isTechnicalName('[MIGRADO] - 001000000000001'));
        System.assertEquals(false, TechnicalAccountCleanupService.isTechnicalName('EMPRESA REAL SRL'));
        System.assertEquals(false, TechnicalAccountCleanupService.isTechnicalName(null));
        System.assertEquals(false, TechnicalAccountCleanupService.isTechnicalAccount(null));

        Account noCust = new Account(RecordTypeId = getAccountRtId('NoCustomer'), Name = 'TEMP-DOC-00Q000000000002');
        insert noCust;
        Account queried = [SELECT Id, Name, RecordType.DeveloperName FROM Account WHERE Id = :noCust.Id];
        System.assertEquals(true, TechnicalAccountCleanupService.isTechnicalAccount(queried));
    }

    @IsTest
    static void testCleanupOnAARDeleteAndPreservationWhenInUse() {
        Id pjRt = getAccountRtId('Personas_Juridicas');
        Id noCustRt = getAccountRtId('NoCustomer');

        Account company1 = new Account(RecordTypeId = pjRt, Name = 'Empresa Cleanup 1 SRL', ACC_RNC__c = '131999111', ACC_CIF__c = '900111');
        Account company2 = new Account(RecordTypeId = pjRt, Name = 'Empresa Cleanup 2 SRL', ACC_RNC__c = '131999222', ACC_CIF__c = '900222');
        Account techAcc = new Account(RecordTypeId = noCustRt, Name = 'TEMP-DOC-00Q000000000010');
        insert new List<Account>{ company1, company2, techAcc };

        Contact techContact = new Contact(AccountId = techAcc.Id, FirstName = 'TEMP', LastName = 'DOC-00Q000000000010');
        insert techContact;

        FinServ__ReciprocalRole__c role = new FinServ__ReciprocalRole__c(
            Name = 'Accionista Cleanup Test',
            FinServ__InverseRole__c = 'Empresa Cleanup Test',
            RecordTypeId = Schema.SObjectType.FinServ__ReciprocalRole__c.getRecordTypeInfosByDeveloperName().get('AccountRole').getRecordTypeId()
        );
        insert role;

        Id aarRt = Schema.SObjectType.FinServ__AccountAccountRelation__c.getRecordTypeInfosByDeveloperName().get('Participante').getRecordTypeId();
        FinServ__AccountAccountRelation__c aar1 = new FinServ__AccountAccountRelation__c(
            RecordTypeId = aarRt, FinServ__Account__c = company1.Id, FinServ__RelatedAccount__c = techAcc.Id,
            FinServ__Role__c = role.Id, FinServ__Active__c = true, AAR_Tipo__c = 'Participante'
        );
        FinServ__AccountAccountRelation__c aar2 = new FinServ__AccountAccountRelation__c(
            RecordTypeId = aarRt, FinServ__Account__c = company2.Id, FinServ__RelatedAccount__c = techAcc.Id,
            FinServ__Role__c = role.Id, FinServ__Active__c = true, AAR_Tipo__c = 'Participante'
        );
        insert new List<FinServ__AccountAccountRelation__c>{ aar1, aar2 };

        Test.startTest();
        // Borrar aar1: techAcc sigue usada por aar2, NO debe eliminarse
        delete aar1;
        System.assertEquals(1, [SELECT COUNT() FROM Account WHERE Id = :techAcc.Id], 'No debe borrarse mientras tenga otra AAR');

        // Borrar aar2: techAcc queda sin referencias, DEBE eliminarse junto con su Contact
        delete aar2;
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM Account WHERE Id = :techAcc.Id], 'Cuenta técnica sin referencias debe eliminarse');
        System.assertEquals(0, [SELECT COUNT() FROM Contact WHERE Id = :techContact.Id], 'Contact técnico debe eliminarse');
    }

    @IsTest
    static void testCleanupOnParticipanteDeleteAndBatch() {
        Id noCustRt = getAccountRtId('NoCustomer');
        Lead pjLead = new Lead(
            RecordTypeId = getLeadRtId('Candidato_Persona_Juridica'),
            LastName = 'Lead PJ Cleanup', Company = 'Lead PJ Cleanup SRL', Status = 'Iniciado',
            LEA_TipoIdentificacion__c = 'RNC', LEA_RNC__c = '131999888'
        );
        Lead pfLead = new Lead(
            RecordTypeId = getLeadRtId('Candidato_Persona_Natural'),
            FirstName = 'Juan', LastName = 'Participante Cleanup', Company = 'Juan Participante Cleanup', Status = 'Iniciado',
            LEA_TipoIdentificacion__c = 'Cédula', LEA_NumIdentificacion__c = '00199988877'
        );
        insert new List<Lead>{ pjLead, pfLead };

        Account techAcc = new Account(RecordTypeId = noCustRt, Name = 'TEMP-DOC-' + pfLead.Id);
        Account orphanTechAcc = new Account(RecordTypeId = noCustRt, Name = 'TEMP-DOC-00Q000000000099');
        insert new List<Account>{ techAcc, orphanTechAcc };

        Participante__c part = new Participante__c(
            PAR_Candidato__c = pjLead.Id,
            PAR_Participante_Candidato__c = pfLead.Id,
            Participante__c = techAcc.Id,
            PAR_Tipo__c = 'Contacto',
            PAR_Cargo__c = 'Representante legal'
        );
        insert part;

        Test.startTest();
        delete part;
        System.assertEquals(0, [SELECT COUNT() FROM Account WHERE Id = :techAcc.Id], 'ParticipanteTrigger debe eliminar cuenta técnica sin usos');

        Database.executeBatch(new TechnicalAccountCleanupBatch(), 50);
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM Account WHERE Id = :orphanTechAcc.Id], 'Batch debe eliminar cuenta técnica huérfana');
    }

    @IsTest
    static void testCleanupTechnicalAccountsForConvertedLeads() {
        Id noCustRt = getAccountRtId('NoCustomer');
        Id personAccRt = getAccountRtId('PersonAccount');
        Id pjLeadRt = getLeadRtId('Candidato_Persona_Juridica');
        Id pfLeadRt = getLeadRtId('Candidato_Persona_Natural');

        Lead pjLead = new Lead(
            RecordTypeId = pjLeadRt,
            LastName = 'PJ Conv Cleanup', Company = 'PJ Conv Cleanup SRL', Status = 'Iniciado',
            LEA_TipoIdentificacion__c = 'RNC', LEA_RNC__c = '131999777'
        );
        Lead pfLead = new Lead(
            RecordTypeId = pfLeadRt,
            FirstName = 'Carlos', LastName = 'Conv Cleanup', Company = 'Carlos Conv Cleanup', Status = 'Iniciado',
            LEA_TipoIdentificacion__c = 'Cédula', LEA_NumIdentificacion__c = '00199977766'
        );
        insert new List<Lead>{ pjLead, pfLead };

        Account convertedAcc = new Account(RecordTypeId = personAccRt, FirstName = 'Carlos', LastName = 'Conv Cleanup', ACC_CIF__c = '889900');
        Account techAcc = new Account(RecordTypeId = noCustRt, Name = 'TEMP-DOC-' + pfLead.Id);
        insert new List<Account>{ convertedAcc, techAcc };

        Participante__c part = new Participante__c(
            PAR_Candidato__c = pjLead.Id,
            PAR_Participante_Candidato__c = pfLead.Id,
            Participante__c = techAcc.Id,
            PAR_Tipo__c = 'Contacto',
            PAR_Cargo__c = 'Representante legal'
        );
        insert part;

        Lead simConverted = (Lead) JSON.deserialize(
            '{"Id":"' + pfLead.Id + '","IsConverted":true,"ConvertedAccountId":"' + convertedAcc.Id + '"}',
            Lead.class
        );

        Test.startTest();
        TechnicalAccountCleanupService.cleanupTechnicalAccountsForConvertedLeads(new Map<Id, Lead>{ pfLead.Id => simConverted });
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM Account WHERE Id = :techAcc.Id], 'Cuenta técnica debe eliminarse tras re-apuntar Participante__c');
        System.assertEquals(1, [SELECT COUNT() FROM Participante__c WHERE PAR_Candidato__c = :pjLead.Id AND Participante__c = :convertedAcc.Id], 'Participante__c debe apuntar a la cuenta convertida');
    }
}
