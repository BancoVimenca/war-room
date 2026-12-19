@isTest
public class ValidatePreQualifyFlowControllerTest {
   
    @isTest
    public static void ValidatePreQualifyFlowControllerPF(){

        List<ValidatePreQualifyFlowController.FlowInputs> flowInpList = new List<ValidatePreQualifyFlowController.FlowInputs>();
        ValidatePreQualifyFlowController.FlowInputs flowInp = new ValidatePreQualifyFlowController.FlowInputs();
        
        List<Account> candidatoPFList = TestDataFactoryPreQualifyFlow.crearBasicCandidatoPF(1);
        List<Historial_laboral__c> historialList = TestDataFactoryPreQualifyFlow.createHistorial(candidatoPFList);
        List<Informacion_Financiera__c> infoFinanList = TestDataFactoryPreQualifyFlow.createBasicInfoFinan(candidatoPFList);
        
        flowInp.account = candidatoPFList[0];
        flowInp.infoFinanciera = infoFinanList[0];
        flowInp.history = historialList[0];
        flowInpList.add(flowInp);        
        List<ValidatePreQualifyFlowController.FlowValidateOutputs> res = ValidatePreQualifyFlowController.validatePrequalify(flowInpList);
        System.assertEquals(1, res.size(), 'Debe devolver un resultado de validación');
    }

    @isTest
    public static void ValidatePreQualifyFlowControllerPF_FSC_AutoSync(){
        List<Account> candidatoPFList = TestDataFactoryPreQualifyFlow.crearBasicCandidatoPF(1);
        Account acc = candidatoPFList[0];
        acc.FirstName = 'SANDY';
        acc.LastName = 'NIVAR';
        acc.ACC_TipoIdentificacion__c = 'Cédula';
        acc.ACC_INT_Tipo_de_identificacion__c = null;
        acc.ACC_NumIdentificacion__c = '40226722920';
        acc.PersonBirthdate = Date.newInstance(1997, 3, 8);
        acc.ACC_Nacionalidad__c = 'REPUBLICA DOMINICANA';
        acc.ACC_INT_Nacionalidad__c = null;
        acc.ACC_Pais_Nacimiento__c = 'REPUBLICA DOMINICANA';
        acc.ACC_INT_Pais_Nacimiento__c = null;
        acc.ACC_Pais_Residencia_Legal__c = 'REPUBLICA DOMINICANA';
        acc.ACC_INT_Pais_Residencia_Legal__c = null;
        acc.ACC_Canales_a_utilizar__c = 'Sucursal';
        acc.ACC_INT_Canales_a_utilizar__c = null;
        acc.ACC_Persona_PEP__c = 'NO';
        update acc;

        acc = [
            SELECT Id, FirstName, LastName, IsPersonAccount, PersonContactId, PersonBirthdate,
                   ACC_Persona_Fisica__c, ACC_TipoIdentificacion__c, ACC_INT_Tipo_de_identificacion__c,
                   ACC_NumIdentificacion__c, ACC_RNC__c, ACC_Fecha_Fundacion__c,
                   ACC_Nacionalidad__c, ACC_INT_Nacionalidad__c,
                   ACC_Pais_Nacimiento__c, ACC_INT_Pais_Nacimiento__c,
                   ACC_Pais_Residencia_Legal__c, ACC_INT_Pais_Residencia_Legal__c,
                   ACC_INT_NumOficina__c, Owner_Alias__c, ACC_Total_Activos__c,
                   ACC_Ventas_Ingresos_Anuales__c, ACC_INT_TipoPersona__c,
                   ACC_ProductosASolicitar__c, ACC_Actividad_Economica__c,
                   ACC_Servicios_a_solicitar__c, ACC_Canales_a_utilizar__c, ACC_INT_Canales_a_utilizar__c,
                   ACC_Tipo_beneficio_final__c, ACC_Relacion_de_dignatarios__c, ACC_Persona_PEP__c,
                   ACC_Nombre_Corto_Comercial__c, ACC_Tipo_Organizacion__c, ACC_INT_Tipo_Estructura_Juridica__c
            FROM Account
            WHERE Id = :acc.Id
            LIMIT 1
        ];

        Informacion_Financiera__c info = new Informacion_Financiera__c(
            INF_Cuenta__c = acc.Id,
            INF_Ingresos__c = 'RD$ 135,001 A RD$ 200,000',
            INF_Fuente_de_ingresos__c = 'Trabajo Independiente',
            INF_INT_Origen_de_los_recursos__c = null
        );
        insert info;

        FinServ__Employment__c emp = new FinServ__Employment__c(
            Name = 'COLMADO TEST',
            FinServ__Contact__c = acc.PersonContactId,
            FinServ__Occupation__c = 'COMERCIANTE AL POR MENOR',
            EMP_Principal__c = true
        );
        insert emp;

        ValidatePreQualifyFlowController.FlowInputs flowInp = new ValidatePreQualifyFlowController.FlowInputs();
        flowInp.account = acc;
        flowInp.infoFinanciera = info;
        flowInp.employment = emp;

        Test.startTest();
        List<ValidatePreQualifyFlowController.FlowValidateOutputs> res = ValidatePreQualifyFlowController.validatePrequalify(
            new List<ValidatePreQualifyFlowController.FlowInputs>{flowInp}
        );
        Test.stopTest();

        System.assertEquals(1, res.size(), 'Debe devolver un resultado de validación FSC');
        System.assert(!res[0].invalidField.contains('Profesión u Oficio'), 'No debe fallar Profesión u Oficio cuando FinServ__Employment__c tiene ocupación');
        System.assert(!res[0].invalidField.contains('Tipo de Identificación'), 'Debe auto-sincronizar ACC_INT_Tipo_de_identificacion__c');
        System.assert(!res[0].invalidField.contains('Nacionalidad/Constitución'), 'Debe auto-sincronizar ACC_INT_Nacionalidad__c');
        System.assert(!res[0].invalidField.contains('País de Nacimiento'), 'Debe auto-sincronizar ACC_INT_Pais_Nacimiento__c');
        System.assert(!res[0].invalidField.contains('Origen de los Recursos'), 'Debe auto-sincronizar INF_INT_Origen_de_los_recursos__c');

        // Caso sin Id en employment (ramas defensivas) y sin ocupación
        ValidatePreQualifyFlowController.FlowInputs flowInpNoId = new ValidatePreQualifyFlowController.FlowInputs();
        flowInpNoId.account = acc;
        flowInpNoId.infoFinanciera = info;
        flowInpNoId.employment = new FinServ__Employment__c(FinServ__Occupation__c = null);
        List<ValidatePreQualifyFlowController.FlowValidateOutputs> resNoOcc = ValidatePreQualifyFlowController.validatePrequalify(
            new List<ValidatePreQualifyFlowController.FlowInputs>{flowInpNoId}
        );
        System.assert(resNoOcc[0].invalidField.contains('Profesión u Oficio'), 'Debe marcar Profesión u Oficio si falta ocupación');
    }

    @isTest
    public static void ValidatePreQualifyFlowControllerPJ(){
        
        List<ValidatePreQualifyFlowController.FlowInputs> flowInpList = new List<ValidatePreQualifyFlowController.FlowInputs>();
        ValidatePreQualifyFlowController.FlowInputs flowInp = new ValidatePreQualifyFlowController.FlowInputs();
        
        List<Account> candidatoPJList = TestDataFactoryPreQualifyFlow.crearBasicCandidatoPJ(1);
        List<Schema.PicklistEntry> orgEntries = Account.ACC_Tipo_Organizacion__c.getDescribe().getPicklistValues();
        for (Schema.PicklistEntry pe : orgEntries) {
            if (pe.isActive()) {
                candidatoPJList[0].ACC_Tipo_Organizacion__c = pe.getValue();
                break;
            }
        }
        update candidatoPJList;

        Account pjAcc = [
            SELECT Id, FirstName, LastName, IsPersonAccount, PersonBirthdate,
                   ACC_Persona_Fisica__c, ACC_TipoIdentificacion__c, ACC_INT_Tipo_de_identificacion__c,
                   ACC_NumIdentificacion__c, ACC_RNC__c, ACC_Fecha_Fundacion__c,
                   ACC_Nacionalidad__c, ACC_INT_Nacionalidad__c,
                   ACC_Pais_Nacimiento__c, ACC_INT_Pais_Nacimiento__c,
                   ACC_Pais_Residencia_Legal__c, ACC_INT_Pais_Residencia_Legal__c,
                   ACC_INT_NumOficina__c, Owner_Alias__c, ACC_Total_Activos__c,
                   ACC_Ventas_Ingresos_Anuales__c, ACC_INT_TipoPersona__c,
                   ACC_ProductosASolicitar__c, ACC_Actividad_Economica__c,
                   ACC_Servicios_a_solicitar__c, ACC_Canales_a_utilizar__c, ACC_INT_Canales_a_utilizar__c,
                   ACC_Tipo_beneficio_final__c, ACC_Relacion_de_dignatarios__c, ACC_Persona_PEP__c,
                   ACC_Nombre_Corto_Comercial__c, ACC_Tipo_Organizacion__c, ACC_INT_Tipo_Estructura_Juridica__c
            FROM Account
            WHERE Id = :candidatoPJList[0].Id
            LIMIT 1
        ];
        List<Informacion_Financiera__c> infoFinanList = TestDataFactoryPreQualifyFlow.createBasicInfoFinan(candidatoPJList);
        List<Participante__c> accionistaList = TestDataFactoryPreQualifyFlow.createBasicAcionista(candidatoPJList);
        List<Participante__c> representanteList = TestDataFactoryPreQualifyFlow.createBasicRepresentante(candidatoPJList);
        
        flowInp.account = pjAcc;
        flowInp.infoFinanciera = infoFinanList[0];
        flowInp.accionista = accionistaList[0];
        flowInp.representante = representanteList[0];
        flowInpList.add(flowInp);        
        List<ValidatePreQualifyFlowController.FlowValidateOutputs> res = ValidatePreQualifyFlowController.validatePrequalify(flowInpList);
        System.assertEquals(1, res.size(), 'Debe devolver un resultado de validación para PJ');
    }    
}