let c = VisionRoute.calendar
let day = c.date(from: DateComponents(year:2028,month:2,day:20))!
var plan = VisionRoute(unit:"pages",month:2,start:10)
precondition(plan.remainingDays(2028,today:day) == 10)
precondition(plan.pace(110,year:2028,today:day,span:7) == 70)
precondition(plan.milestone(110) == 11)
plan.entries[VisionRoute.key(day)] = 50
precondition(plan.lastWeek(day) == 50)
precondition(plan.pace(110,year:2028,today:day,span:7) == 35)
precondition(plan.pace(110,year:2028,today:day,span:30) == 50)
let late = c.date(from: DateComponents(year:2028,month:3,day:1))!
precondition(plan.lastWeek(late) == 0)
precondition(plan.remainingDays(2028,today:late) == 0)
let legacy = try JSONDecoder().decode(VisionGoal.self,from:JSONEncoder().encode(VisionGoal(year:2028)))
precondition(legacy.route == nil)
var goal = VisionGoal.guided(2028)
goal.target = 110
goal.route = plan
let copy = goal.nextYear()
precondition(copy.route?.amount == 60 && copy.route?.entries.isEmpty == true)
print("Roadmap checks passed")
precondition(plan.paceLabel(110,year:2028,today:day) == "Next 7 days  +35    •    Next 10 days  +50")
precondition(plan.paceLabel(110,year:2028,today:plan.deadline(2028)) == "Today  +50")
var simple = VisionGoal(year:2027)
simple.title = "My first home"
precondition(simple.route == nil && simple.milestones.isEmpty && simple.progress(0) == 0)
simple.finished = true
simple.due = "2027-10-14"
let saved = try JSONDecoder().decode(VisionGoal.self,from:JSONEncoder().encode(simple))
precondition(saved.progress(0) == saved.total && saved.due == simple.due)
precondition(saved.nextYear().due == nil)
let pendingGoal = VisionGoal(year:2027,title:"Travel",pending:true)
let achieved = pendingGoal.marked(true)
precondition(achieved.finished && achieved.pending == false && achieved.achievedOn != nil)
let reopened = achieved.marked(false)
precondition(!reopened.finished && reopened.achievedOn == nil)
var example = VisionGoal(year:2027,title:"Buy my first home")
let suggestions = example.ideas(done:false,today:"2027-03-10")
precondition(suggestions.count == 3 && suggestions.first!.contains("neighborhoods"))
example.title = "Study Spanish"
precondition(example.ideas(done:false,today:"2027-03-10")[0].contains("phrase"))
precondition(example.ideas(done:true,today:"2027-03-10")[0].contains("lesson"))
let firstHome = VisionGoal(year:2027,title:"Buy my first home",pending:true)
let actions = firstHome.suggestedActions
precondition(actions.count == 4 && actions.first!.contains("home"))
let started = firstHome.toggleAction(actions[0])
precondition(started.pending == false && started.guideChecks.count == 1 && started.progress(0) == 0)
let revised = started.editAction(actions[0],text:"Check the commute").editAction(nil,text:"Visit the neighborhood")
let restoredPlan = try JSONDecoder().decode(VisionGoal.self,from:JSONEncoder().encode(revised))
precondition(restoredPlan.guideChecks.contains("Check the commute") && restoredPlan.suggestedActions.count == 5)
precondition(restoredPlan.editAction(nil,text:"Check the commute") == revised)
precondition(restoredPlan.editAction("Check the commute",text:"").guideChecks.isEmpty)
let allDone = actions.reduce(firstHome) { $0.toggleAction($1) }
precondition(allDone.guideChecks.count == 4 && !allDone.finished)
precondition(allDone.nextYear().guideChecks.count == 4)
