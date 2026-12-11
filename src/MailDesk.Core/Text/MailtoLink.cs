using System.Text;
using MailDesk.Core.Models;

namespace MailDesk.Core.Text;

/// <summary>
/// Turns a mailto: link (RFC 6068) into a draft. Only To, Cc, Bcc, Subject and Body are read; every other
/// field is ignored, notably "attach" and "attachment", which some clients once honoured and which let a web
/// page quietly attach a local file. Line breaks are stripped from address and subject fields so a link cannot
/// smuggle in extra headers. The result is only ever a draft: nothing is sent until the user clicks Send.
/// </summary>
public static class MailtoLink
{
    private const int MaxLength = 32 * 1024;

    public static bool IsMailto(string? text) =>
        text is not null && text.TrimStart().StartsWith("mailto:", StringComparison.OrdinalIgnoreCase);

    public static bool TryParse(string? link, out OutgoingMessage draft)
    {
        draft = new OutgoingMessage();
        if (!IsMailto(link) || link!.Length > MaxLength) return false;

        var rest = link.Trim()["mailto:".Length..];
        var hash = rest.IndexOf('#');
        if (hash >= 0) rest = rest[..hash];
        var q = rest.IndexOf('?');
        var path = q >= 0 ? rest[..q] : rest;
        var query = q >= 0 ? rest[(q + 1)..] : "";

        var to = new List<string>();
        var cc = new List<string>();
        var bcc = new List<string>();
        AddAddresses(to, Decode(path));

        foreach (var pair in query.Split('&', StringSplitOptions.RemoveEmptyEntries))
        {
            var eq = pair.IndexOf('=');
            var name = Decode(eq >= 0 ? pair[..eq] : pair).Trim().ToLowerInvariant();
            var value = eq >= 0 ? Decode(pair[(eq + 1)..]) : "";
            switch (name)
            {
                case "to": AddAddresses(to, value); break;
                case "cc": AddAddresses(cc, value); break;
                case "bcc": AddAddresses(bcc, value); break;
                case "subject": if (draft.Subject.Length == 0) draft.Subject = SingleLine(value); break;
                case "body": if (draft.TextBody.Length == 0) draft.TextBody = NormaliseNewlines(value); break;
                // attach, attachment, in-reply-to and anything else: ignored on purpose.
            }
        }

        draft.To = string.Join(", ", to.Distinct(StringComparer.OrdinalIgnoreCase));
        draft.Cc = string.Join(", ", cc.Distinct(StringComparer.OrdinalIgnoreCase));
        draft.Bcc = string.Join(", ", bcc.Distinct(StringComparer.OrdinalIgnoreCase));
        return true;
    }

    private static void AddAddresses(List<string> into, string value)
    {
        foreach (var part in SingleLine(value).Split([',', ';'], StringSplitOptions.RemoveEmptyEntries))
        {
            var address = part.Trim();
            if (address.Length > 0) into.Add(address);
        }
    }

    // RFC 6068 says '+' is a literal plus (it is valid in addresses), so only %XX escapes are decoded.
    private static string Decode(string s)
    {
        try { return Uri.UnescapeDataString(s); }
        catch (UriFormatException) { return s; }
    }

    private static string SingleLine(string s)
    {
        var sb = new StringBuilder(s.Length);
        foreach (var c in s) sb.Append(char.IsControl(c) ? ' ' : c);
        return sb.ToString().Trim();
    }

    private static string NormaliseNewlines(string s) =>
        s.Replace("\r\n", "\n").Replace('\r', '\n').Replace("\n", Environment.NewLine);
}
