@IsTest
private class LeadCandidatePolicyTest {
    private static Lead passport(String document) {
        return new Lead(
            RecordTypeId = Lead.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName()
                .get('Candidato_Persona_Natural').getRecordTypeId(),
            FirstName = 'Prueba', LastName = 'Pasaporte', Company = 'Prueba Pasaporte',
            Status = 'Iniciado', LEA_TipoIdentificacion__c = 'Pasaporte',
            LEA_NumIdentificacion__c = document,
            LEA_Pais_Nacimiento__c = 'REPUBLICA DOMINICANA',
            LEA_Nacionalidad__c = 'REPUBLICA DOMINICANA',
            LEA_PersonBirthdate__c = Date.today().addYears(-30)
        );
    }

    private class ListsMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest request) {
            HttpResponse result = new HttpResponse();
            result.setStatusCode(200);
            result.setStatus('OK');
            result.setBody(
                '<soap:Envelope xmlns:soap="http://schemas.xmlsoap.org/soap/envelope/">' +
                '<soap:Body>' +
                '<ListOfBREAIFuncionGeneral>' +
                '<Result>' +
                '<ErrorCode>000</ErrorCode>' +
                '<ErrorText>TRANSACCION PROCESADA</ErrorText>' +
                '<Response>' +
                '<NumDocumento>938470123</NumDocumento>' +
                '<TipoDocumento>Pasaporte</TipoDocumento>' +
                '<CoincidenciaLI>N</CoincidenciaLI>' +
                '<CoincidenciaLE>N</CoincidenciaLE>' +
                '<Listas></Listas>' +
                '</Response>' +
                '</Result>' +
                '</ListOfBREAIFuncionGeneral>' +
                '</soap:Body>' +
                '</soap:Envelope>'
            );
            return result;
        }
    }

    @IsTest static void passportCreationAndQualificationDoNotSubmitApproval() {
        Test.startTest();
        Lead candidate = passport('938470121');
        insert candidate;
        INT001_LEAD_VAER_Controller_FSC.Response result =
            INT001_LEAD_VAER_Controller_FSC.updateAccount(candidate.Id);
        System.assertEquals(true, result.skipPep);
        System.assertEquals(0, Limits.getCallouts());
        LeadCandidatePolicy.submitElectoralFailure(candidate.Id, 'Passport is exempt');
        Test.stopTest();
        System.assertEquals('INICIADO', [SELECT Status FROM Lead WHERE Id = :candidate.Id].Status.toUpperCase());
        System.assertEquals(0, [SELECT COUNT() FROM ProcessInstance WHERE TargetObjectId = :candidate.Id]);
    }

    @IsTest static void passportCanReachValidatedThroughListsFromInitialState() {
        Lead candidate = passport('938470123');
        candidate.Status = 'Calificado';
        insert candidate;
        insert new Matriz_lista_control__c(
            MAT_Coincidencia_en_listas_externas__c = 'N', MAT_Coincidencia_en_listas__c = 'N',
            MAT_Resultado_validacion__c = 'Aprobado', MAT_Estado__c = 'Validado',
            MAT_Sub_estado__c = 'Aceptado'
        );
        Test.setMock(HttpCalloutMock.class, new ListsMock());
        Test.startTest();
        INT003_ValidarContraLista_Controller_FSC.Response result =
            INT003_LEAD_ValidarContraList_Controller.validatePF(candidate.Id);
        Test.stopTest();
        System.assertNotEquals(null, result);
        Lead saved = [SELECT Status, LEA_Resultado_Validacion__c FROM Lead WHERE Id = :candidate.Id];
        System.assertEquals('VALIDADO', saved.Status.toUpperCase());
        System.assertEquals('APROBADO', saved.LEA_Resultado_Validacion__c != null ? saved.LEA_Resultado_Validacion__c.toUpperCase() : null);
    }

    @IsTest static void listEntryAcceptsAllowedStatesForBothDocuments() {
        System.assertEquals(false, LeadCandidatePolicy.canValidateLists(null));
        System.assertEquals(false, LeadCandidatePolicy.canValidateLists(new Lead()));
        for (String document : new List<String>{'Cédula', 'Pasaporte'}) {
            for (String state : new List<String>{'Iniciado', 'Calificado', 'Validado', 'Aprobado'}) {
                for (String storedState : new List<String>{state, state.toUpperCase(), state.toLowerCase()}) {
                    System.assertEquals(true,
                        LeadCandidatePolicy.canValidateLists(new Lead(Status = storedState, LEA_TipoIdentificacion__c = document)),
                        document + ' / ' + storedState);
                }
            }
            for (String state : new List<String>{'Rechazado', 'Convertido', 'Pendiente', ''}) {
                System.assertEquals(false,
                    LeadCandidatePolicy.canValidateLists(new Lead(Status = state, LEA_TipoIdentificacion__c = document)),
                    document + ' / ' + state);
            }
        }
    }

    @IsTest static void conversionRequiresApprovedListsAndPreviousStateForBothDocuments() {
        Id leadId = (Id) '00Q000000000001';
        for (String document : new List<String>{'Cédula', 'Pasaporte'}) {
            for (String state : new List<String>{'Iniciado', 'Calificado', 'Validado', 'Aprobado'}) {
                for (String listResult : new List<String>{'Aprobado', 'En revisión', 'Rechazado', null}) {
                    Lead previous = (Lead) JSON.deserialize('{"Id":"'+leadId+'","IsConverted":false}', Lead.class);
                    previous.Status = state;
                    Lead current = (Lead) JSON.deserialize('{"Id":"'+leadId+'","IsConverted":true}', Lead.class);
                    current.LEA_TipoIdentificacion__c = document;
                    current.LEA_Resultado_Validacion__c = listResult;
                    LeadCandidatePolicy.validateConversion(new List<Lead>{current}, new Map<Id,Lead>{leadId=>previous});
                    Boolean allowed = (state == 'Validado' || state == 'Aprobado') && listResult == 'Aprobado';
                    System.assertEquals(!allowed, current.hasErrors(), document+' / '+state+' / '+listResult);
                }
            }
        }
    }

    @IsTest static void realConversionFromInitialStateIsBlocked() {
        Lead candidate = passport('938470124');
        candidate.LEA_Persona_PEP__c = 'NO';
        candidate.LEA_Resultado_Validacion__c = 'Aprobado';
        insert candidate;
        Database.LeadConvert request = new Database.LeadConvert();
        request.setLeadId(candidate.Id);
        request.setConvertedStatus([SELECT MasterLabel FROM LeadStatus WHERE IsConverted = true LIMIT 1].MasterLabel);
        request.setDoNotCreateOpportunity(true);
        Test.startTest();
        Database.LeadConvertResult result = Database.convertLead(request, false);
        Test.stopTest();
        System.assertEquals(false, result.isSuccess());
        System.assertEquals(false, [SELECT IsConverted FROM Lead WHERE Id = :candidate.Id].IsConverted);
    }

    @IsTest static void failedCedulaIsSubmittedOnceAndPassportNeverIs() {
        Lead candidate = passport('938470125');
        insert candidate;
        candidate.LEA_TipoIdentificacion__c = 'Cédula';
        update candidate;
        Test.startTest();
        LeadCandidatePolicy.submitElectoralFailure(candidate.Id, 'No encontrado');
        LeadCandidatePolicy.submitElectoralFailure(candidate.Id, 'Reintento');
        Test.stopTest();
        System.assertEquals('INICIADO', [SELECT Status FROM Lead WHERE Id = :candidate.Id].Status.toUpperCase());
        System.assertEquals(1, [SELECT COUNT() FROM ProcessInstance WHERE TargetObjectId = :candidate.Id AND Status = 'Pending']);
    }

    @IsTest static void transactionalErrorsAreNotSubmittedToTechQueue() {
        Lead candidate = passport('938470126');
        insert candidate;
        candidate.LEA_TipoIdentificacion__c = 'Cédula';
        update candidate;

        System.assertEquals(false, LeadCandidatePolicy.shouldSubmitTechApproval('You have uncommitted work pending. Please commit or rollback before calling out'));
        System.assertEquals(false, LeadCandidatePolicy.shouldSubmitTechApproval('Callout after DML is not allowed'));
        System.assertEquals(false, LeadCandidatePolicy.shouldSubmitTechApproval('System.LimitException: Too many SOQL queries: 101'));
        System.assertEquals(true, LeadCandidatePolicy.shouldSubmitTechApproval('Documento no encontrado en padrón'));
        System.assertEquals(true, LeadCandidatePolicy.shouldSubmitTechApproval(null));

        Test.startTest();
        LeadCandidatePolicy.submitElectoralFailure(candidate.Id, 'You have uncommitted work pending. Please commit or rollback before calling out');
        LeadCandidatePolicy.submitRncFailure(candidate.Id, 'You have uncommitted work pending');
        Test.stopTest();

        System.assertEquals(0, [SELECT COUNT() FROM ProcessInstance WHERE TargetObjectId = :candidate.Id AND Status = 'Pending'],
            'Errores de uncommitted work pending no deben derivar el prospecto a la cola de tecnología.');
    }

    @IsTest static void conversionTargetAccountGuardEnforcesPfAndPjOnly() {
        Id pfLeadRt = Lead.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Natural').getRecordTypeId();
        Id pjLeadRt = Lead.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Candidato_Persona_Juridica').getRecordTypeId();
        Id noCustRt = Account.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('NoCustomer').getRecordTypeId();
        Id pjAccRt = Account.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('Personas_Juridicas').getRecordTypeId();
        Id indBusRt = Account.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('IndustriesBusiness').getRecordTypeId();
        Id paAccRt = Account.SObjectType.getDescribe().getRecordTypeInfosByDeveloperName().get('PersonAccount').getRecordTypeId();

        Account noCust = new Account(RecordTypeId = noCustRt, Name = 'TEMP-DOC-00Q000000000777');
        Account pjAcc = new Account(RecordTypeId = pjAccRt, Name = 'Empresa Guard Test SRL', ACC_RNC__c = '131777888', ACC_CIF__c = '777888');
        Account indBusAcc = new Account(RecordTypeId = indBusRt, Name = 'Industries Business Test', ACC_CIF__c = '777890');
        Account paAcc = new Account(RecordTypeId = paAccRt, FirstName = 'Ana', LastName = 'Guard', ACC_CIF__c = '777889');
        insert new List<Account>{ noCust, pjAcc, indBusAcc, paAcc };

        Id lid = (Id) '00Q000000000777';
        Lead prev = (Lead) JSON.deserialize('{"Id":"' + lid + '","IsConverted":false}', Lead.class);

        // 1. Bloquear conversión a NoCustomer
        Lead toNoCust = (Lead) JSON.deserialize('{"Id":"' + lid + '","IsConverted":true,"ConvertedAccountId":"' + noCust.Id + '"}', Lead.class);
        toNoCust.RecordTypeId = pfLeadRt;
        LeadCandidatePolicy.validateConversionTargetAccount(new List<Lead>{ toNoCust }, new Map<Id, Lead>{ lid => prev });
        System.assertEquals(true, toNoCust.hasErrors(), 'Debe bloquear conversión hacia NoCustomer');

        // 2. Bloquear PF -> PJ
        Lead pfToPj = (Lead) JSON.deserialize('{"Id":"' + lid + '","IsConverted":true,"ConvertedAccountId":"' + pjAcc.Id + '"}', Lead.class);
        pfToPj.RecordTypeId = pfLeadRt;
        LeadCandidatePolicy.validateConversionTargetAccount(new List<Lead>{ pfToPj }, new Map<Id, Lead>{ lid => prev });
        System.assertEquals(true, pfToPj.hasErrors(), 'Debe bloquear Lead PF -> Account PJ');

        // 3. Bloquear PJ -> PA
        Lead pjToPa = (Lead) JSON.deserialize('{"Id":"' + lid + '","IsConverted":true,"ConvertedAccountId":"' + paAcc.Id + '"}', Lead.class);
        pjToPa.RecordTypeId = pjLeadRt;
        LeadCandidatePolicy.validateConversionTargetAccount(new List<Lead>{ pjToPa }, new Map<Id, Lead>{ lid => prev });
        System.assertEquals(true, pjToPa.hasErrors(), 'Debe bloquear Lead PJ -> PersonAccount');

        // 4. Bloquear PJ -> IndustriesBusiness
        Lead pjToIndBus = (Lead) JSON.deserialize('{"Id":"' + lid + '","IsConverted":true,"ConvertedAccountId":"' + indBusAcc.Id + '"}', Lead.class);
        pjToIndBus.RecordTypeId = pjLeadRt;
        LeadCandidatePolicy.validateConversionTargetAccount(new List<Lead>{ pjToIndBus }, new Map<Id, Lead>{ lid => prev });
        System.assertEquals(true, pjToIndBus.hasErrors(), 'Debe bloquear Lead PJ -> IndustriesBusiness');

        // 5. Bloquear sin ConvertedAccountId
        Lead noAcc = (Lead) JSON.deserialize('{"Id":"' + lid + '","IsConverted":true}', Lead.class);
        noAcc.RecordTypeId = pfLeadRt;
        LeadCandidatePolicy.validateConversionTargetAccount(new List<Lead>{ noAcc }, new Map<Id, Lead>{ lid => prev });
        System.assertEquals(true, noAcc.hasErrors(), 'Debe bloquear conversión sin ConvertedAccountId');

        // 5. Permitir PF -> PA y PJ -> PJ
        Lead pfOk = (Lead) JSON.deserialize('{"Id":"' + lid + '","IsConverted":true,"ConvertedAccountId":"' + paAcc.Id + '"}', Lead.class);
        pfOk.RecordTypeId = pfLeadRt;
        LeadCandidatePolicy.validateConversionTargetAccount(new List<Lead>{ pfOk }, new Map<Id, Lead>{ lid => prev });
        System.assertEquals(false, pfOk.hasErrors(), 'Debe permitir Lead PF -> PersonAccount');

        Lead pjOk = (Lead) JSON.deserialize('{"Id":"' + lid + '","IsConverted":true,"ConvertedAccountId":"' + pjAcc.Id + '"}', Lead.class);
        pjOk.RecordTypeId = pjLeadRt;
        LeadCandidatePolicy.validateConversionTargetAccount(new List<Lead>{ pjOk }, new Map<Id, Lead>{ lid => prev });
        System.assertEquals(false, pjOk.hasErrors(), 'Debe permitir Lead PJ -> Personas_Juridicas');
    }
}