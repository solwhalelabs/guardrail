package guardrail2

import (
	"chain/runtime"
	"strings"
	"testing"

	"gno.land/p/nt/avl/v0"
	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/p/nt/urequire/v0"

	gr "gno.land/p/g15j97euunvdrgyv9klk4jjv3h0x8n9kzcqsmxr9/guardrail2"
)

var (
	alice = testutils.TestAddress("alice") // owner
	bob   = testutils.TestAddress("bob")   // recipient
	carol = testutils.TestAddress("carol") // recipient
	bot   = testutils.TestAddress("bot")   // operator
	mallo = testutils.TestAddress("mallory")
)

func reset() {
	policies = avl.NewTree()
	byOwner = avl.NewTree()
	nextID = 1
}

func TestCreateAndRender(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	h := runtime.ChainHeight()
	id := Create(cross(cur), "Team ops", "ugnot", 100, 50, 1000, 5, h+10_000, string(bob)+","+string(carol), "")
	uassert.Equal(t, 1, id)
	e := mustGet(1)
	uassert.Equal(t, alice, e.P.Owner)
	uassert.Equal(t, 1, e.P.Version)
	uassert.Equal(t, "ACTIVE", Status(1))
	uassert.Equal(t, "UNKNOWN", Status(99))
	uassert.Equal(t, int64(1000), Remaining(1))
	uassert.Equal(t, int64(-1), Remaining(99))

	home := Render("")
	uassert.True(t, strings.Contains(home, "Guardrail"))
	uassert.True(t, strings.Contains(home, "Team ops"))
	page := Render("p/1")
	uassert.True(t, strings.Contains(page, "Policy #1: Team ops"), page)
	uassert.True(t, strings.Contains(page, "1000 per 50 blocks"), page)
	uassert.True(t, strings.Contains(Render("o/"+string(alice)), "Team ops"))
	uassert.True(t, strings.Contains(Render("o/"+string(bob)), "owns no policies"))
	uassert.True(t, strings.Contains(Render("p/77"), "no policy #77"))
	uassert.True(t, strings.Contains(Render("p/abc"), "not a policy id"))
	uassert.True(t, strings.Contains(Render("o/nope"), "not a valid address"))
	uassert.True(t, strings.Contains(Render("zzz"), "Not found"))
}

func TestCreateRejectsBadInput(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	h := runtime.ChainHeight()
	bad := func(msg string, f func()) { uassert.AbortsWithMessage(t, cur, msg, f) }
	bad(gr.ErrNameEmpty.Error(), func() { Create(cross(cur), " ", "ugnot", 0, 0, 0, 0, 0, "", "") })
	bad(gr.ErrBadDenom.Error(), func() { Create(cross(cur), "x", "UGNOT", 0, 0, 0, 0, 0, "", "") })
	bad(gr.ErrNegative.Error(), func() { Create(cross(cur), "x", "ugnot", -5, 0, 0, 0, 0, "", "") })
	bad(gr.ErrWindowPair.Error(), func() { Create(cross(cur), "x", "ugnot", 0, 10, 0, 0, 0, "", "") })
	bad(gr.ErrExpiryPast.Error(), func() { Create(cross(cur), "x", "ugnot", 0, 0, 0, 0, h, "", "") })
	bad(gr.ErrBadAddress.Error(), func() { Create(cross(cur), "x", "ugnot", 0, 0, 0, 0, 0, "nope", "") })
	bad(gr.ErrListOverlap.Error(), func() { Create(cross(cur), "x", "ugnot", 0, 0, 0, 0, 0, string(bob), string(bob)) })
	bad(gr.ErrInvisibleChars.Error(), func() { Create(cross(cur), "ev\u202eil", "ugnot", 0, 0, 0, 0, 0, "", "") })
	uassert.Equal(t, 1, nextID) // nothing was stored
}

func TestOwnerPolicyCap(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	for i := 0; i < maxPoliciesPerOwner; i++ {
		Create(cross(cur), "p", "ugnot", 0, 0, 0, 0, 0, "", "")
	}
	uassert.AbortsWithMessage(t, cur, "an address can own at most 20 policies", func() {
		Create(cross(cur), "p", "ugnot", 0, 0, 0, 0, 0, "", "")
	})
	testing.SetRealm(testing.NewUserRealm(bob)) // another owner is unaffected
	uassert.Equal(t, 21, Create(cross(cur), "p", "ugnot", 0, 0, 0, 0, 0, "", ""))
}

func TestSpendMetersBudget(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	Create(cross(cur), "budget", "ugnot", 300, 100, 500, 2, 0, "", "")

	uassert.Equal(t, "OK", Spend(cross(cur), 1, string(bob), 300))
	uassert.Equal(t, int64(200), Remaining(1))

	// cooldown: the very next block is too soon
	testing.SkipHeights(1)
	uassert.True(t, strings.HasPrefix(Spend(cross(cur), 1, string(bob), 50), "COOLDOWN"))
	testing.SkipHeights(2)
	// per-payment cap
	uassert.True(t, strings.HasPrefix(Spend(cross(cur), 1, string(bob), 301), "OVER_TX_CAP"))
	// window budget
	res := Spend(cross(cur), 1, string(bob), 250)
	uassert.True(t, strings.HasPrefix(res, "OVER_WINDOW"), res)
	uassert.True(t, strings.Contains(res, "200 left"), res)
	uassert.Equal(t, "OK", Spend(cross(cur), 1, string(carol), 200))
	uassert.Equal(t, int64(0), Remaining(1))

	e := mustGet(1)
	uassert.Equal(t, 2, e.Allowed)
	uassert.Equal(t, 3, e.Denied)
	uassert.Equal(t, int64(500), e.U.Spent)

	// the window runs out: the budget is back
	testing.SkipHeights(100)
	uassert.Equal(t, int64(500), Remaining(1))
	uassert.Equal(t, "OK", Spend(cross(cur), 1, string(bob), 300))

	page := Render("p/1")
	uassert.True(t, strings.Contains(page, "`denied`"), page)
	uassert.True(t, strings.Contains(page, "`spend`"), page)
}

func TestCheckIsReadOnly(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	Create(cross(cur), "ro", "ugnot", 100, 0, 0, 0, 0, string(bob), "")
	uassert.Equal(t, "OK", Check(1, string(bob), 100))
	uassert.True(t, strings.HasPrefix(Check(1, string(carol), 1), "NOT_ALLOWED"))
	uassert.True(t, strings.HasPrefix(Check(1, string(bob), 101), "OVER_TX_CAP"))
	uassert.Equal(t, "UNKNOWN_POLICY", Check(9, string(bob), 1))
	e := mustGet(1)
	uassert.Equal(t, 0, e.Allowed+e.Denied)
	uassert.Equal(t, 1, len(e.Log)) // only the "create" line
	// dry run on the page
	page := Render("p/1?to=" + string(bob) + "&amount=100")
	uassert.True(t, strings.Contains(page, "✅"), page)
	page = Render("p/1?to=" + string(carol) + "&amount=1")
	uassert.True(t, strings.Contains(page, "NOT\\_ALLOWED") || strings.Contains(page, "NOT_ALLOWED"), page)
	page = Render("p/1?to=" + string(bob) + "&amount=abc")
	uassert.True(t, strings.Contains(page, "BAD"), page)
}

func TestOnlyOwnerEdits(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	Create(cross(cur), "own", "ugnot", 0, 0, 0, 0, 0, "", "")
	SetOperator(cross(cur), 1, string(bot))
	testing.SetRealm(testing.NewUserRealm(mallo))
	for name, f := range map[string]func(){
		"pause":    func() { Pause(cross(cur), 1) },
		"resume":   func() { Resume(cross(cur), 1) },
		"limits":   func() { SetLimits(cross(cur), 1, 1, 0, 0, 0, 0) },
		"lists":    func() { SetLists(cross(cur), 1, string(bob), "") },
		"operator": func() { SetOperator(cross(cur), 1, string(mallo)) },
	} {
		uassert.AbortsWithMessage(t, cur, "only the policy owner can do this", f, name)
	}
	uassert.AbortsWithMessage(t, cur, "only the policy owner or its operator can record spends", func() {
		Spend(cross(cur), 1, string(bob), 1)
	})
	// the operator can spend but not edit
	testing.SetRealm(testing.NewUserRealm(bot))
	uassert.Equal(t, "OK", Spend(cross(cur), 1, string(bob), 1))
	uassert.AbortsWithMessage(t, cur, "only the policy owner can do this", func() { Pause(cross(cur), 1) })
	uassert.AbortsWithMessage(t, cur, "no such policy", func() { Pause(cross(cur), 42) })
}

func TestEditsPauseAndOperator(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	h := runtime.ChainHeight()
	Create(cross(cur), "edit", "ugnot", 10, 0, 0, 0, 0, "", "")
	uassert.True(t, strings.HasPrefix(Spend(cross(cur), 1, string(bob), 11), "OVER_TX_CAP"))

	SetLimits(cross(cur), 1, 50, 0, 0, 0, h+1000)
	uassert.Equal(t, 2, mustGet(1).P.Version)
	uassert.Equal(t, "OK", Spend(cross(cur), 1, string(bob), 11))
	uassert.AbortsWithMessage(t, cur, gr.ErrWindowPair.Error(), func() { SetLimits(cross(cur), 1, 50, 5, 0, 0, 0) })

	SetLists(cross(cur), 1, "", string(bob))
	uassert.Equal(t, 3, mustGet(1).P.Version)
	uassert.True(t, strings.HasPrefix(Spend(cross(cur), 1, string(bob), 1), "BLOCKED"))
	uassert.AbortsWithMessage(t, cur, gr.ErrListOverlap.Error(), func() { SetLists(cross(cur), 1, string(bob), string(bob)) })

	Pause(cross(cur), 1)
	uassert.Equal(t, "PAUSED", Status(1))
	uassert.True(t, strings.HasPrefix(Spend(cross(cur), 1, string(carol), 1), "PAUSED"))
	uassert.True(t, strings.Contains(Render("p/1"), "PAUSED"))
	Resume(cross(cur), 1)
	uassert.Equal(t, "OK", Spend(cross(cur), 1, string(carol), 1))

	SetOperator(cross(cur), 1, string(bot))
	uassert.Equal(t, bot, mustGet(1).P.Operator)
	SetOperator(cross(cur), 1, "")
	uassert.Equal(t, address(""), mustGet(1).P.Operator)
	uassert.AbortsWithMessage(t, cur, gr.ErrBadAddress.Error(), func() { SetOperator(cross(cur), 1, "nope") })
	uassert.AbortsWithMessage(t, cur, "give exactly one operator address", func() {
		SetOperator(cross(cur), 1, string(bob)+","+string(carol))
	})

	testing.SkipHeights(2000) // past the expiry set above
	uassert.Equal(t, "EXPIRED", Status(1))
	uassert.True(t, strings.HasPrefix(Spend(cross(cur), 1, string(carol), 1), "EXPIRED"))
}

func TestActivityLogIsBounded(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	Create(cross(cur), "log", "ugnot", 1, 0, 0, 0, 0, "", "")
	for i := 0; i < logCap+10; i++ {
		Spend(cross(cur), 1, string(bob), 2) // each one is refused and logged
	}
	e := mustGet(1)
	urequire.Equal(t, logCap, len(e.Log))
	uassert.Equal(t, "denied", e.Log[0].Kind) // the "create" line has been dropped
	uassert.Equal(t, logCap+10, e.Denied)
}

func TestNamesCannotInjectMarkdown(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	Create(cross(cur), "[click](http://evil.example) @bob", "ugnot", 0, 0, 0, 0, 0, "", "")
	page := Render("p/1") + Render("")
	uassert.False(t, strings.Contains(page, "[click](http"), page)
	uassert.False(t, strings.Contains(page, " @bob"), page)
}

func TestHomeListsLatestFirst(cur realm, t *testing.T) {
	reset()
	testing.SetRealm(testing.NewUserRealm(alice))
	for i := 0; i < maxHome+3; i++ {
		Create(cross(cur), "n"+string(rune('a'+i)), "ugnot", 0, 0, 0, 0, 0, "", "")
	}
	home := Render("")
	uassert.True(t, strings.Contains(home, "**13** policies"), home)
	uassert.True(t, strings.Contains(home, "#13 nm"), home)
	uassert.False(t, strings.Contains(home, "#3 nc"), home)
}
