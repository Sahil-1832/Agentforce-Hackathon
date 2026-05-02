trigger ClaimItemTrigger on ClaimItem (after insert, after update) {
    ClaimItemHandler.handle(Trigger.new, Trigger.oldMap);
    ClaimItemHandler.calculateRiskFromItems(Trigger.new);
}