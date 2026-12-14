/// The recommendation rule of the template "ShipmentDelay": of two possibilities
/// of a run, which one should the desk plan for? SCO asks for every pair and
/// recommends the one that wins.
///
/// A possibility that loses baskets wins over one that loses none. Of two that
/// lose baskets the shorter delay wins: it is the first day the plan breaks, the
/// one to call the supplier about. A truck that does not arrive has no days.
/// optionA and optionB carry the impact results by the names of the impact rules.
Class AdventDesk.Scenario.Comparator Extends Ens.Rule.Definition
{

Parameter RuleAssistClass = "Ens.Rule.GeneralBusinessRuleAssist";

XData RuleDefinition [ XMLNamespace = "http://www.intersystems.com/rule" ]
{
<ruleDefinition alias="" context="SC.Core.BP.Message.ComparatorContext" production="">
<ruleSet title="Which delay to plan for" effectiveBegin="" effectiveEnd="">
<rule name="Baskets lost against none">
<when condition="(optionA.BasketsLost &gt; 0) &amp;&amp; (optionB.BasketsLost &lt;= 0)">
<return>"A"</return>
</when>
<when condition="(optionB.BasketsLost &gt; 0) &amp;&amp; (optionA.BasketsLost &lt;= 0)">
<return>"B"</return>
</when>
</rule>
<rule name="No baskets lost either way">
<when condition="(optionA.BasketsLost &lt;= 0) &amp;&amp; (optionB.BasketsLost &lt;= 0)">
<return>"equal"</return>
</when>
</rule>
<rule name="The first day the plan breaks">
<when condition="(optionA.DaysLate != &quot;&quot;) &amp;&amp; ((optionB.DaysLate = &quot;&quot;) || (optionA.DaysLate &lt; optionB.DaysLate))">
<return>"A"</return>
</when>
<when condition="(optionB.DaysLate != &quot;&quot;) &amp;&amp; ((optionA.DaysLate = &quot;&quot;) || (optionB.DaysLate &lt; optionA.DaysLate))">
<return>"B"</return>
</when>
</rule>
<return>"equal"</return>
</ruleSet>
</ruleDefinition>
}

}
