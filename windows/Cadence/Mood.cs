using System;
using System.Collections.Generic;
using System.Linq;

namespace Cadence;

/// <summary>The feeling of a lyric line, guessed from its words. Used by the Terminal style.</summary>
public enum Mood { Love, Heartbreak, Longing, Hype, Chill, Angry, Hopeful, Neutral }

public static class Moods
{
    public static string Label(this Mood m) => m switch
    {
        Mood.Love => "in love", Mood.Heartbreak => "heartbroken", Mood.Longing => "missing you",
        Mood.Hype => "hyped", Mood.Chill => "chilling", Mood.Angry => "fired up",
        Mood.Hopeful => "dreaming", _ => "vibing",
    };

    /// <summary>How the Terminal style writes a line: call(extra"lyric").</summary>
    public static (string Call, string Extra) Code(this Mood m) => m switch
    {
        Mood.Love => ("love.confess", ""), Mood.Heartbreak => ("heart.ache", ""), Mood.Longing => ("miss", "you, "),
        Mood.Hype => ("party.turnUp", ""), Mood.Chill => ("night.drift", ""), Mood.Angry => ("throw Rage", ""),
        Mood.Hopeful => ("dream.chase", ""), _ => ("sing", ""),
    };

    static readonly Dictionary<Mood, string[]> Words = new()
    {
        [Mood.Love] = new[] { "love", "lover", "loving", "loved", "kiss", "kisses", "baby", "babe", "darling", "honey", "heart",
            "hold", "touch", "together", "mine", "sweet", "beautiful", "adore", "crush", "forever", "lips", "yours" },
        [Mood.Heartbreak] = new[] { "cry", "crying", "cried", "tears", "tear", "broken", "break", "breaking", "goodbye", "alone", "lonely",
            "hurt", "hurts", "pain", "sorry", "lost", "sad", "gone", "leave", "leaving", "left", "lie", "lies",
            "apart", "empty", "regret", "bleed", "scars", "save" },
        [Mood.Longing] = new[] { "miss", "missing", "remember", "wish", "waiting", "wait", "far", "someday", "again", "memories",
            "yesterday", "used", "home", "call", "return", "anymore", "still" },
        [Mood.Hype] = new[] { "party", "dance", "dancing", "jump", "loud", "wild", "club", "drink", "drinks", "crazy", "money", "fire",
            "lit", "shake", "move", "bounce", "rich", "celebrate", "turn", "run", "faster", "go" },
        [Mood.Chill] = new[] { "night", "tonight", "moon", "sleep", "slow", "easy", "ride", "drive", "calm", "breathe", "sky",
            "stars", "star", "lights", "city", "ocean", "waves", "midnight", "late", "float" },
        [Mood.Angry] = new[] { "hate", "fight", "war", "kill", "mad", "rage", "gun", "blood", "scream", "damn", "enemy", "revenge",
            "devil", "burn", "burning", "fuck", "shit", "done", "liar" },
        [Mood.Hopeful] = new[] { "dream", "dreams", "hope", "sun", "sunshine", "light", "rise", "fly", "free", "smile", "happy",
            "alive", "believe", "shine", "gold", "wonder", "tomorrow", "better", "heaven", "high" },
    };

    static readonly Dictionary<string, Mood> Lookup = Words.SelectMany(kv => kv.Value.Select(w => (w, kv.Key)))
        .GroupBy(p => p.w).ToDictionary(g => g.Key, g => g.First().Key);

    static readonly Dictionary<string, Mood> Cache = new();

    /// <summary>The strongest feeling in a piece of text, or Neutral.</summary>
    public static Mood Of(string text)
    {
        if (Cache.TryGetValue(text, out var hit)) return hit;
        var score = new Dictionary<Mood, int>();
        foreach (var w in text.ToLowerInvariant().Split(c => !char.IsLetter(c) && c != '\''))
            if (w.Length > 0 && Lookup.TryGetValue(w, out var m)) score[m] = score.GetValueOrDefault(m) + 1;
        var best = score.Count == 0 ? Mood.Neutral
            : score.OrderByDescending(kv => kv.Value).ThenBy(kv => (int)kv.Key).First().Key;
        if (Cache.Count > 500) Cache.Clear();
        Cache[text] = best;
        return best;
    }

    static IEnumerable<string> Split(this string s, Func<char, bool> isSeparator)
    {
        int start = 0;
        for (int i = 0; i <= s.Length; i++)
            if (i == s.Length || isSeparator(s[i])) { if (i > start) yield return s[start..i]; start = i + 1; }
    }
}
