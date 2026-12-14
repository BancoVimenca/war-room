/**
 * @description SOL_00000012 - Componente E:
 *              Trigger en FinServ__AccountAccountRelation__c para asegurar
 *              la homologación continua de campos snapshot AAR_*.
 * @author Solución SOL_00000012
 */
trigger AARTrigger on FinServ__AccountAccountRelation__c (before insert, before update, after delete) {
    if (Trigger.isBefore) {
        if (Trigger.isInsert) {
            AARTriggerHandler.handleBeforeInsert(Trigger.new);
        } else if (Trigger.isUpdate) {
            AARTriggerHandler.handleBeforeUpdate(Trigger.new, Trigger.oldMap);
        }
    } else if (Trigger.isAfter && Trigger.isDelete) {
        AARTriggerHandler.handleAfterDelete(Trigger.old);
    }
}