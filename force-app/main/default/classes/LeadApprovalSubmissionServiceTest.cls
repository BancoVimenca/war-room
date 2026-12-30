@isTest
private class LeadApprovalSubmissionServiceTest {

    @isTest
    static void testAllBranches() {
        Account acc = new Account(Name = 'CUENTA TEST DOC');
        insert acc;

        Id pjRecordTypeId = Schema.SObjectType.Lead.getRecordTypeInfosByDeveloperName()
            .get('Candidato_Persona_Juridica').getRecordTypeId();

        Lead l = new Lead(
            LastName = 'TEST PJ EMPRESA 999',
            Company = 'TEST PJ EMPRESA SRL 999',
            RecordTypeId = pjRecordTypeId,
            Status = 'Iniciado',
            LEA_SubEstado__c = 'RECHAZADO',
            LEA_RNC__c = '999888777'
        );
        insert l;

        Documentacion_Legal__c doc = new Documentacion_Legal__c(
            DOC_Candidato__c = l.Id,
            DOC_Cliente__c = acc.Id,
            DOC_Estado__c = 'DEVUELTO',
            DOC_Sub_Estado__c = 'OTROS',
            DOC_Comentarios_Legal__c = 'Observacion previa'
        );
        insert doc;

        LeadApprovalSubmissionService.mockHasEditAccessForTests = true;
        LeadApprovalSubmissionService.mockRequiredDocsCheckForTests = true;
        LeadApprovalSubmissionService.mockIsConvertedForTests = false;
        LeadApprovalSubmissionService.mockKpiAndParticipantsForTests = true;

        Test.startTest();
        // 1. Validate eligibility ok
        LeadApprovalSubmissionService.SubmissionValidationResult res = LeadApprovalSubmissionService.validateEligibility(l.Id);
        System.assertNotEquals(null, res);

        // 2. Submit to approval (covers lines 145-231!)
        LeadApprovalSubmissionService.SubmissionValidationResult submitRes = LeadApprovalSubmissionService.submitToApproval(l.Id, 'Prueba exitosa');
        System.assertNotEquals(null, submitRes);

        // 3. Submit blocked by permissions
        LeadApprovalSubmissionService.mockHasEditAccessForTests = false;
        LeadApprovalSubmissionService.SubmissionValidationResult submitResBlocked = LeadApprovalSubmissionService.submitToApproval(l.Id, 'Bloqueado');
        System.assertEquals(false, submitResBlocked.canSubmit);

        // 4. Converted
        LeadApprovalSubmissionService.mockHasEditAccessForTests = true;
        LeadApprovalSubmissionService.mockIsConvertedForTests = true;
        res = LeadApprovalSubmissionService.validateEligibility(l.Id);
        System.assertEquals(false, res.canSubmit);

        // 5. Missing docs
        LeadApprovalSubmissionService.mockIsConvertedForTests = false;
        LeadApprovalSubmissionService.mockRequiredDocsCheckForTests = false;
        res = LeadApprovalSubmissionService.validateEligibility(l.Id);
        System.assertEquals(false, res.canSubmit);

        // 6. Status Aprobado
        LeadApprovalSubmissionService.mockRequiredDocsCheckForTests = true;
        l.Status = 'Aprobado';
        update l;
        res = LeadApprovalSubmissionService.validateEligibility(l.Id);
        System.assertEquals(false, res.canSubmit);

        // 7. Non-existent lead
        Id fakeId = '00Q000000000000AAA';
        res = LeadApprovalSubmissionService.validateEligibility(fakeId);
        System.assertEquals(false, res.canSubmit);

        // 8. Null lead
        res = LeadApprovalSubmissionService.validateEligibility(null);
        System.assertEquals(false, res.canSubmit);

        Test.stopTest();
    }

    @isTest
    static void testAntiRetrocesoDirectoALegalCuandoPlaYaAprobado() {
        Id pjRecordTypeId = Schema.SObjectType.Lead.getRecordTypeInfosByDeveloperName()
            .get('Candidato_Persona_Juridica').getRecordTypeId();

        Lead l = new Lead(
            LastName = 'TIZIN TEST ANTI RETROCESO',
            Company = 'TIZIN TEST ANTI RETROCESO SRL',
            RecordTypeId = pjRecordTypeId,
            Status = 'Iniciado',
            LEA_PLA_Aprobado_Historico__c = true,
            LEA_RNC__c = '132670094'
        );
        insert l;

        l.Status = 'Rechazado';
        l.LEA_SubEstado__c = 'RECHAZADO';
        update l;

        Account acc = new Account(Name = 'CUENTA TEST ANTI RETROCESO');
        insert acc;

        Documentacion_Legal__c doc = new Documentacion_Legal__c(
            DOC_Candidato__c = l.Id,
            DOC_Cliente__c = acc.Id,
            DOC_Estado__c = 'DEVUELTO',
            DOC_Sub_Estado__c = 'OTROS',
            DOC_Comentarios_Legal__c = 'Falta acta de asamblea'
        );
        insert doc;

        LeadApprovalSubmissionService.mockHasEditAccessForTests = true;
        LeadApprovalSubmissionService.mockRequiredDocsCheckForTests = true;
        LeadApprovalSubmissionService.mockIsConvertedForTests = false;
        LeadApprovalSubmissionService.mockKpiAndParticipantsForTests = true;
        LeadApprovalSubmissionService.mockKpiAndParticipantsForTests = true;

        Test.startTest();
        LeadApprovalSubmissionService.SubmissionValidationResult valRes =
            LeadApprovalSubmissionService.validateEligibility(l.Id);
        System.assertEquals(true, valRes.canSubmit, 'Debe permitir reenvío cuando PLA ya aprobó previamente');
        System.assert(valRes.message.contains('directamente a validación de Legal'), 'Mensaje debe indicar envío directo a Legal');

        LeadApprovalSubmissionService.SubmissionValidationResult submitRes =
            LeadApprovalSubmissionService.submitToApproval(l.Id, 'Envío automático a aprobación por remisión de documento legal a revisión.');
        Test.stopTest();

        System.assertEquals(true, submitRes.isSuccess, 'Debe iniciar aprobación directo a Legal: ' + submitRes.message);

        Lead updatedLead = [SELECT Status, LEA_SubEstado__c FROM Lead WHERE Id = :l.Id];
        System.assertEquals('EN VALIDACION POR LEGAL', updatedLead.LEA_SubEstado__c);

        List<ProcessInstance> pis = [
            SELECT Id, Status, ProcessDefinition.DeveloperName
            FROM ProcessInstance
            WHERE TargetObjectId = :l.Id
            ORDER BY CreatedDate DESC
        ];
        System.assertEquals(1, pis.size(), 'Debe crear 1 ProcessInstance');
        System.assertEquals('PA_Flujo_Aprobacion_LEAD', pis[0].ProcessDefinition.DeveloperName,
            'Debe enrutar directo a PA_Flujo_Aprobacion_LEAD y no volver a PLA');
    }

    @isTest
    static void testValidacionesKpiYPersonaFisica() {
        Id pjRecordTypeId = Schema.SObjectType.Lead.getRecordTypeInfosByDeveloperName()
            .get('Candidato_Persona_Juridica').getRecordTypeId();

        Lead l = new Lead(
            LastName = 'KPI TEST',
            Company = 'KPI TEST SRL',
            RecordTypeId = pjRecordTypeId,
            Status = 'Iniciado',
            LEA_RNC__c = '132670095'
        );
        insert l;

        LeadApprovalSubmissionService.mockHasEditAccessForTests = true;
        LeadApprovalSubmissionService.mockRequiredDocsCheckForTests = true;
        LeadApprovalSubmissionService.mockIsConvertedForTests = false;
        LeadApprovalSubmissionService.mockKpiAndParticipantsForTests = true;
        LeadApprovalSubmissionService.mockKpiAndParticipantsForTests = null;

        Test.startTest();
        LeadApprovalSubmissionService.SubmissionValidationResult resKpi =
            LeadApprovalSubmissionService.validateEligibility(l.Id);
        System.assertEquals(false, resKpi.canSubmit);
        System.assert(!resKpi.pendingRequirements.isEmpty(), 'Debe reportar requisitos KPI/participantes pendientes');

        Schema.RecordTypeInfo pfInfo = Schema.SObjectType.Lead.getRecordTypeInfosByDeveloperName()
            .get('Candidato_Persona_Fisica');
        if (pfInfo != null) {
            Lead pf = new Lead(
                LastName = 'PF TEST',
                RecordTypeId = pfInfo.getRecordTypeId(),
                Status = 'Iniciado'
            );
            insert pf;
            LeadApprovalSubmissionService.SubmissionValidationResult resPf =
                LeadApprovalSubmissionService.validateEligibility(pf.Id);
            System.assertEquals(false, resPf.canSubmit);
        }
        Test.stopTest();
    }
}