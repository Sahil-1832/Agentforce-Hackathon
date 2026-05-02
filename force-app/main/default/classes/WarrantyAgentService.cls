public with sharing class WarrantyAgentService {

    @AuraEnabled
    public static String sendPromptToAgent(String prompt) {
        try {
            // Your Agent API Name
            String agentApiName = 'Electra_Cars_Warranty_Claim_Agent';

            // Optional: maintain session 
            String sessionId = null;

            // Create Invocable Action
            Invocable.Action action = Invocable.Action.createCustomAction(
                'generateAiAgentResponse',
                agentApiName
            );

            // Set required input
            action.setInvocationParameter('userMessage', prompt);

            // Optional session handling
            if (sessionId != null) {
                action.setInvocationParameter('sessionId', sessionId);
            }

            // Invoke agent
            List<Invocable.Action.Result> results = action.invoke();

            if (results != null && !results.isEmpty()) {
                Invocable.Action.Result result = results[0];

                // Extract response
                String agentResponse = (String) result.getOutputParameters()
                    .get('agentResponse');

                return agentResponse;
            }

            return 'No response from agent';

        } catch (Exception e) {
            return 'Error: ' + e.getMessage();
        }
    }
}