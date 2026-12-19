@isTest
public class PreQualifyFlowControllerTest {

    @isTest
    public static void runTest(){
        Test.setMock(HttpCalloutMock.class, new RESTMockPreQualifyFlow());

        PreQualifyFlowController.FlowInputs toPrequalify = new PreQualifyFlowController.FlowInputs();
        List<Account> account = TestDataFactoryPreQualifyFlow.crearBasicCandidatoPJ(1);
        toPrequalify.account = account[0];
        toPrequalify.infoFinanciera = TestDataFactoryPreQualifyFlow.createInfoFinan(account)[0];
        toPrequalify.accionista = TestDataFactoryPreQualifyFlow.createBasicAcionista(account)[0];
        toPrequalify.representante = TestDataFactoryPreQualifyFlow.createBasicRepresentante(account)[0];

        Test.startTest();
        List<PreQualifyFlowController.FlowOutputs> outputs = PreQualifyFlowController.prequalify(
            new List<PreQualifyFlowController.FlowInputs>{toPrequalify}
        );
        Test.stopTest();

        System.assertEquals(1, outputs.size(), 'Debe retornar una respuesta para PJ');
        System.assertEquals(account[0].Id, outputs[0].accountId, 'Debe retornar el AccountId correcto');
    }

    @isTest
    public static void runTestPersonAccountFSC(){
        Test.setMock(HttpCalloutMock.class, new RESTMockPreQualifyFlow());

        List<Account> accList = TestDataFactoryPreQualifyFlow.crearBasicCandidatoPF(1);
        Account acc = [
            SELECT Id, FirstName, LastName, MiddleName, Suffix, IsPersonAccount, PersonContactId, PersonBirthdate,
                   ACC_Persona_Fisica__c, ACC_TipoIdentificacion__c, ACC_NumIdentificacion__c,
                   FinServ__IndividualId__c, ACC_RNC__c, ACC_CIF__c,
                   ACC_Nacionalidad__c, ACC_Posee_Otra_Nacionalidad__c,
                   ACC_INT_NumOficina__c, Owner_Alias__c, ACC_Total_Activos__c, ACC_Ventas_Ingresos_Anuales__c,
                   ACC_INT_TipoPersona__c, ACC_ProductosASolicitar__c, ACC_Actividad_Economica__c,
                   ACC_Tipo_Actividad__c, Industry, ACC_Servicios_a_solicitar__c,
                   ACC_Tipo_beneficio_final__c, ACC_Relacion_de_dignatarios__c, ACC_Persona_PEP__c,
                   ACC_Nombre_Corto_Comercial__c, ACC_DeclaracionSiProyectaManejarEfectivo__c,
                   ACC_DeclaracionSiManejaOpInternacionales__c, ACC_Familiar_PEP__c,
                   ACC_Colaborador_de_PEP__c, ACC_Relacion_ent_alto_riesgo__c,
                   ACC_Rango_de_Transacciones_estimadas__c, ACC_IndicarVolMensualEstimadoTransaccion__c,
                   ACC_Fecha_Fundacion__c
            FROM Account
            WHERE Id = :accList[0].Id
            LIMIT 1
        ];
        List<Informacion_Financiera__c> infoList = TestDataFactoryPreQualifyFlow.createBasicInfoFinan(accList);

        FinServ__Employment__c emp = new FinServ__Employment__c(
            Name = 'Empresa Test FSC',
            FinServ__Contact__c = acc.PersonContactId,
            FinServ__Occupation__c = 'COMERCIANTE AL POR MENOR',
            EMP_Principal__c = true
        );
        insert emp;

        PreQualifyFlowController.FlowInputs toPrequalify = new PreQualifyFlowController.FlowInputs();
        toPrequalify.account = acc;
        toPrequalify.infoFinanciera = infoList[0];
        toPrequalify.employment = emp;

        Test.startTest();
        List<PreQualifyFlowController.FlowOutputs> outputs = PreQualifyFlowController.prequalify(
            new List<PreQualifyFlowController.FlowInputs>{toPrequalify}
        );
        Test.stopTest();

        System.assertEquals(1, outputs.size(), 'Debe retornar una respuesta para PF FSC');
        System.assertEquals(acc.Id, outputs[0].accountId, 'Debe retornar el AccountId correcto para PF FSC');
    }
}