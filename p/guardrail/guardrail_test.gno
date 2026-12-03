package guardrail2

import (
	"strings"
	"testing"

	"gno.land/p/nt/testutils/v0"
	"gno.land/p/nt/uassert/v0"
	"gno.land/p/nt/urequire/v0"
)

var (
	alice = testutils.TestAddress("alice")
	bob   = testutils.TestAddress("bob")
	carol = testutils.TestAddress("carol")
	dave  = testutils.TestAddress("dave")
)

func basePolicy() *Policy {
	return &Policy{ID: 1, Owner: alice, Name: "ops", Denom: "ugnot", Version: 1}
}

func TestEvaluate_NoRulesAllowsAnyValidPayment(t *testing.T) {
	v := Evaluate(basePolicy(), Usage{}, string(bob), 5, 100)
	uassert.True(t, v.Allowed)
	uassert.Equal(t, CodeOK, v.Code)
	uassert.Equal(t, "OK", v.String())
}

func TestEvaluate_Paused(t *testing.T) {
	p := basePolicy()
	p.Paused = true
	v := Evaluate(p, Usage{}, string(bob), 5, 100)
	uassert.False(t, v.Allowed)
	uassert.Equal(t, CodePaused, v.Code)
}

func TestEvaluate_Expiry(t *testing.T) {
	p := basePolicy()
	p.ExpiresAt = 200
	uassert.True(t, Evaluate(p, Usage{}, string(bob), 1, 200).Allowed) // last valid height
	v := Evaluate(p, Usage{}, string(bob), 1, 201)
	uassert.Equal(t, CodeExpired, v.Code)
}

func TestEvaluate_BadAmountAndRecipient(t *testing.T) {
	p := basePolicy()
	for _, amt := range []int64{0, -1, MaxAmount + 1} {
		uassert.Equal(t, CodeBadAmount, Evaluate(p, Usage{}, string(bob), amt, 1).Code)
	}
	for _, r := range []string{"", "bob", "g1", "g1xyz", "0x1234", strings.ToUpper(string(bob))} {
		uassert.Equal(t, CodeBadRecipient, Evaluate(p, Usage{}, r, 1, 1).Code, "recipient "+r)
	}
}

func TestEvaluate_BlockBeatsAllow(t *testing.T) {
	p := basePolicy()
	p.Allow = []address{bob, carol}
	p.Block = []address{carol} // overlap is rejected on creation; Evaluate still rejects the overlapping address
	uassert.Equal(t, CodeBlocked, Evaluate(p, Usage{}, string(carol), 1, 1).Code)
	uassert.True(t, Evaluate(p, Usage{}, string(bob), 1, 1).Allowed)
	uassert.Equal(t, CodeNotAllowed, Evaluate(p, Usage{}, string(dave), 1, 1).Code)
}

func TestEvaluate_BlockListAlone(t *testing.T) {
	p := basePolicy()
	p.Block = []address{dave}
	uassert.Equal(t, CodeBlocked, Evaluate(p, Usage{}, string(dave), 1, 1).Code)
	uassert.True(t, Evaluate(p, Usage{}, string(bob), 1, 1).Allowed)
}

func TestEvaluate_PerTxCap(t *testing.T) {
	p := basePolicy()
	p.PerTxMax = 100
	uassert.True(t, Evaluate(p, Usage{}, string(bob), 100, 1).Allowed)
	v := Evaluate(p, Usage{}, string(bob), 101, 1)
	uassert.Equal(t, CodeOverTxCap, v.Code)
	uassert.True(t, strings.Contains(v.Detail, "101"))
}

func TestEvaluate_Cooldown(t *testing.T) {
	p := basePolicy()
	p.CooldownBlocks = 10
	u := Apply(p, Usage{}, 5, 100)
	uassert.Equal(t, CodeCooldown, Evaluate(p, u, string(bob), 1, 109).Code)
	v := Evaluate(p, u, string(bob), 1, 105)
	uassert.True(t, strings.Contains(v.Detail, "5 more blocks"))
	uassert.True(t, Evaluate(p, u, string(bob), 1, 110).Allowed)
	// no payment recorded yet: the cooldown does not apply
	uassert.True(t, Evaluate(p, Usage{}, string(bob), 1, 0).Allowed)
}

func TestWindowBudget(t *testing.T) {
	p := basePolicy()
	p.WindowBlocks = 100
	p.WindowMax = 1000
	u := Usage{}
	uassert.Equal(t, int64(1000), Remaining(p, u, 50))

	uassert.True(t, Evaluate(p, u, string(bob), 600, 50).Allowed)
	u = Apply(p, u, 600, 50) // window opens at 50, ends before 150
	uassert.Equal(t, int64(400), Remaining(p, u, 60))

	v := Evaluate(p, u, string(bob), 401, 60)
	uassert.Equal(t, CodeOverWindow, v.Code)
	uassert.True(t, strings.Contains(v.Detail, "400 left"))
	uassert.True(t, Evaluate(p, u, string(bob), 400, 60).Allowed)
	u = Apply(p, u, 400, 60)
	uassert.Equal(t, int64(0), Remaining(p, u, 149))
	uassert.Equal(t, CodeOverWindow, Evaluate(p, u, string(bob), 1, 149).Code)

	// window [50,150) has run out at height 150: a fresh budget opens
	uassert.Equal(t, int64(1000), Remaining(p, u, 150))
	uassert.True(t, Evaluate(p, u, string(bob), 1000, 150).Allowed)
	u = Apply(p, u, 1000, 150)
	uassert.Equal(t, int64(150), u.WindowStart)
	uassert.Equal(t, int64(1000), u.Spent)
	uassert.Equal(t, 3, u.Count)
}

func TestWindowNoWindowPolicyHasNoRemaining(t *testing.T) {
	uassert.Equal(t, int64(-1), Remaining(basePolicy(), Usage{}, 1))
}

func TestApplyKeepsRunningTotalWithoutWindow(t *testing.T) {
	p := basePolicy()
	u := Apply(p, Usage{}, 7, 10)
	u = Apply(p, u, 5, 11)
	uassert.Equal(t, int64(12), u.Spent)
	uassert.Equal(t, int64(11), u.LastSpend)
	uassert.Equal(t, 2, u.Count)
}

func TestRuleOrder(t *testing.T) {
	// Several rules fail at once: the first in the documented order wins.
	p := basePolicy()
	p.Paused = true
	p.PerTxMax = 1
	p.Block = []address{bob}
	uassert.Equal(t, CodePaused, Evaluate(p, Usage{}, string(bob), 50, 1).Code)
	p.Paused = false
	uassert.Equal(t, CodeBlocked, Evaluate(p, Usage{}, string(bob), 50, 1).Code)
	p.Block = nil
	uassert.Equal(t, CodeOverTxCap, Evaluate(p, Usage{}, string(bob), 50, 1).Code)
}

// An invariant sweep: whatever the sequence of payments, recorded payments
// never exceed the window budget, never exceed the per-payment cap, and never
// land inside the cooldown.
func TestInvariantsHold(t *testing.T) {
	p := basePolicy()
	p.PerTxMax = 300
	p.WindowBlocks = 50
	p.WindowMax = 700
	p.CooldownBlocks = 3
	p.Allow = []address{bob, carol}
	who := []string{string(bob), string(carol), string(dave)}

	seed := uint64(12345)
	next := func() uint64 { // small deterministic LCG
		seed = seed*6364136223846793005 + 1442695040888963407
		return seed >> 33
	}
	var u Usage
	h := int64(1)
	windowSpent := map[int64]int64{} // window start -> recorded total
	lastRecorded := int64(-1000)
	allowed, denied := 0, 0
	for i := 0; i < 2000; i++ {
		h += int64(next() % 9)
		amt := int64(next()%400) + 1
		to := who[next()%3]
		v := Evaluate(p, u, to, amt, h)
		if !v.Allowed {
			denied++
			continue
		}
		allowed++
		urequire.True(t, amt <= p.PerTxMax, "per-tx cap broken")
		urequire.True(t, to != string(dave), "non-allowed recipient was allowed")
		urequire.True(t, h-lastRecorded >= p.CooldownBlocks, "cooldown broken")
		lastRecorded = h
		u = Apply(p, u, amt, h)
		windowSpent[u.WindowStart] += amt
		urequire.True(t, windowSpent[u.WindowStart] <= p.WindowMax, "window budget broken")
		urequire.True(t, u.Spent == windowSpent[u.WindowStart], "usage drifted from the independent tally")
	}
	urequire.True(t, allowed > 100, "sweep should allow a fair number of payments")
	urequire.True(t, denied > 100, "sweep should deny a fair number of payments")
}

func TestValidateName(t *testing.T) {
	n, err := ValidateName("  Team ops  ")
	uassert.NoError(t, err)
	uassert.Equal(t, "Team ops", n)
	_, err = ValidateName("   ")
	uassert.ErrorIs(t, err, ErrNameEmpty)
	_, err = ValidateName(strings.Repeat("a", 41))
	uassert.ErrorIs(t, err, ErrNameTooLong)
	_, err = ValidateName("a\nb")
	uassert.ErrorIs(t, err, ErrControlChars)
	_, err = ValidateName("a\u202eb") // right-to-left override
	uassert.ErrorIs(t, err, ErrInvisibleChars)
	_, err = ValidateName("a\u200bb") // zero-width space
	uassert.ErrorIs(t, err, ErrInvisibleChars)
	_, err = ValidateName("a\u2028b")
	uassert.ErrorIs(t, err, ErrInvisibleChars)
	_, err = ValidateName("bad\xffbytes")
	uassert.ErrorIs(t, err, ErrBadUTF8)
	_, err = ValidateName("Café ☕")
	uassert.NoError(t, err)
}

func TestValidateDenom(t *testing.T) {
	for _, ok := range []string{"ugnot", "usdc", "a1", "x"} {
		uassert.NoError(t, ValidateDenom(ok), ok)
	}
	for _, bad := range []string{"", "UGNOT", "1abc", "u-gnot", "ugnot/x", strings.Repeat("a", 17), "u gnot"} {
		uassert.ErrorIs(t, ValidateDenom(bad), ErrBadDenom, bad)
	}
}

func TestValidateLimits(t *testing.T) {
	uassert.NoError(t, ValidateLimits(0, 0, 0, 0, 0, 10))
	uassert.NoError(t, ValidateLimits(100, 50, 1000, 5, 11, 10))
	uassert.ErrorIs(t, ValidateLimits(-1, 0, 0, 0, 0, 10), ErrNegative)
	uassert.ErrorIs(t, ValidateLimits(0, 0, 0, -1, 0, 10), ErrNegative)
	uassert.ErrorIs(t, ValidateLimits(MaxAmount+1, 0, 0, 0, 0, 10), ErrTooLarge)
	uassert.ErrorIs(t, ValidateLimits(0, MaxBlocks+1, 5, 0, 0, 10), ErrTooLarge)
	uassert.ErrorIs(t, ValidateLimits(0, 50, 0, 0, 0, 10), ErrWindowPair)
	uassert.ErrorIs(t, ValidateLimits(0, 0, 50, 0, 0, 10), ErrWindowPair)
	uassert.ErrorIs(t, ValidateLimits(0, 0, 0, 0, 10, 10), ErrExpiryPast)
	uassert.ErrorIs(t, ValidateLimits(0, 0, 0, 0, 9, 10), ErrExpiryPast)
}

func TestParseAddrList(t *testing.T) {
	l, err := ParseAddrList("")
	uassert.NoError(t, err)
	uassert.Equal(t, 0, len(l))

	csv := string(carol) + " , " + string(bob) + "," + string(bob) + ","
	l, err = ParseAddrList(csv)
	uassert.NoError(t, err)
	urequire.Equal(t, 2, len(l)) // de-duplicated
	uassert.True(t, l[0] < l[1])  // sorted

	_, err = ParseAddrList(string(bob) + ",nope")
	uassert.ErrorIs(t, err, ErrBadAddress)
	_, err = ParseAddrList("0x" + strings.Repeat("a", 40))
	uassert.ErrorIs(t, err, ErrBadAddress)

	var many []string
	for i := 0; i < MaxListLen+1; i++ {
		many = append(many, string(testutils.TestAddress("user"+string(rune('a'+i%26))+string(rune('a'+i/26)))))
	}
	_, err = ParseAddrList(strings.Join(many, ","))
	uassert.ErrorIs(t, err, ErrListTooLong)
}

func TestCheckDisjoint(t *testing.T) {
	uassert.NoError(t, CheckDisjoint([]address{alice}, []address{bob}))
	uassert.ErrorIs(t, CheckDisjoint([]address{alice, bob}, []address{bob}), ErrListOverlap)
}

func TestInline(t *testing.T) {
	out := Inline("hi @bob [x](http://e.com) g1abc *bold*")
	uassert.False(t, strings.Contains(out, "[x]("), out)
	uassert.True(t, strings.Contains(out, "\\@bob"), out)
	uassert.False(t, strings.Contains(out, " g1abc"), out)
}
