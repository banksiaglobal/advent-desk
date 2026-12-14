/// An impact rule of the template "ShipmentDelay" as a BPL process: SCO sends it
/// the snapshot of one possibility ("the truck is two days late") and it answers
/// with the gift baskets that can no longer be built by the horizon. The counting
/// is AdventDesk.Scenario.Rules.BasketsLost(), on AdventDesk.Core.Impact.
/// An item of the SCO production: the template names it by the name of that item.
Class AdventDesk.Scenario.BasketsLost Extends Ens.BusinessProcessBPL [ ClassType = persistent ]
{

/// BPL Definition
XData BPL [ XMLNamespace = "http://www.intersystems.com/bpl" ]
{
<process language='objectscript' request='SC.Core.BP.Message.ImpactRequest' response='SC.Core.BP.Message.ImpactResponse' height='2000' width='2000' >
<sequence xend='200' yend='450' >
<trace name='Which snapshot' value='"Baskets lost in snapshot "_request.snapshotId' xpos='200' ypos='250' />
<assign name='Count the baskets lost' property='response.impactResult' value='##class(AdventDesk.Scenario.Rules).BasketsLost(request.snapshotId)' action='set' xpos='200' ypos='350' />
</sequence>
</process>
}

}
