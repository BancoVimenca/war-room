/**
* @description       : Controlador invocable para Precalificación de riesgo en Account (soporte FSC FinServ__Employment__c y legacy)
* @author            : Kevin Vega H
* @group             :
* @last modified on  : 18-12-2026
* @last modified by  : Matias Calvente (BVWAR-694)
**/
public class PreQualifyFlowController {

    public class FlowInputs {
        @InvocableVariable public Account account;
        @InvocableVariable public Historial_laboral__c history;
        @InvocableVariable public FinServ__Employment__c employment;
        @InvocableVariable public Participante__c accionista;
        @InvocableVariable public Participante__c representante;
        @InvocableVariable public Informacion_Financiera__c infoFinanciera;
    }
    
    public class FlowOutputs {
        @InvocableVariable public Id accountId;
        @InvocableVariable public String clientRating;
    }
    
    @InvocableMethod(label='Prequalify' description='allows us to qualify the prospect before linking it as a client' callout=true)
    public static List<FlowOutputs> prequalify(FlowInputs[] toPrequalify) {
        try {
            
            FlowOutputs[] responses = new List<FlowOutputs>();
            for (FlowInputs record : toPrequalify) {
                PreQualifyFlowModel body;
                String clientRating;

                if (record.employment != null || (record.account != null && record.account.IsPersonAccount && record.history == null)) {
                    body = PreQualifyFlowHandler_FSC.createBody(record.account, record.infoFinanciera, null, null, record.employment);
                    System.debug(body);
                    clientRating = PreQualifyFlowHandler_FSC.prequalifyClient(body);
                } else {
                    body = PreQualifyFlowHandler.createBody(record.account, record.infoFinanciera, record.accionista, record.representante, record.history);
                    System.debug(body);
                    clientRating = PreQualifyFlowHandler.prequalifyClient(body);
                }
                
                FlowOutputs response = new FlowOutputs();
                response.accountId = record.account.Id;
                response.clientRating = clientRating;
                responses.add(response);
            }
            return responses;
        } catch (System.FlowException e) { throw new HandledException(e.getMessage()); }
    }            
}