using MailDesk.Core.Text;

namespace MailDesk.Tests;

public sealed class MailtoLinkTests
{
    [Fact]
    public void Plain_address_becomes_the_recipient()
    {
        Assert.True(MailtoLink.TryParse("mailto:pat@example.test", out var d));
        Assert.Equal("pat@example.test", d.To);
        Assert.Equal("", d.Subject);
    }

    [Fact]
    public void Fields_are_decoded_and_merged()
    {
        Assert.True(MailtoLink.TryParse(
            "MAILTO:pat@example.test,sam@example.test?to=lee@example.test&CC=kim@example.test&bcc=x@example.test" +
            "&subject=Hello%20there%20%26%20welcome&body=Line%20one%0D%0ALine%20two", out var d));
        Assert.Equal("pat@example.test, sam@example.test, lee@example.test", d.To);
        Assert.Equal("kim@example.test", d.Cc);
        Assert.Equal("x@example.test", d.Bcc);
        Assert.Equal("Hello there & welcome", d.Subject);
        Assert.Equal("Line one" + Environment.NewLine + "Line two", d.TextBody);
    }

    [Fact]
    public void Plus_stays_a_plus_and_encoded_at_signs_decode()
    {
        Assert.True(MailtoLink.TryParse("mailto:pat+news%40example.test?subject=a+b", out var d));
        Assert.Equal("pat+news@example.test", d.To);
        Assert.Equal("a+b", d.Subject);
    }

    [Fact]
    public void Attachments_and_header_injection_are_refused()
    {
        Assert.True(MailtoLink.TryParse(
            "mailto:pat@example.test?attach=C:%5CUsers%5Csecret.txt&attachment=/etc/passwd" +
            "&subject=Hi%0D%0ABcc:%20evil@example.test&in-reply-to=%3Cx%40y%3E", out var d));
        Assert.Empty(d.Attachments);
        Assert.DoesNotContain('\n', d.Subject);
        Assert.DoesNotContain('\r', d.Subject);
        Assert.Equal("", d.Bcc);
        Assert.Null(d.InReplyTo);
    }

    [Fact]
    public void Empty_recipient_with_subject_only_is_allowed()
    {
        Assert.True(MailtoLink.TryParse("mailto:?subject=Feedback", out var d));
        Assert.Equal("", d.To);
        Assert.Equal("Feedback", d.Subject);
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("https://example.test")]
    [InlineData("C:\\file.txt")]
    public void Non_mailto_input_is_rejected(string? input)
    {
        Assert.False(MailtoLink.TryParse(input, out _));
    }

    [Fact]
    public void Bad_escapes_do_not_throw()
    {
        Assert.True(MailtoLink.TryParse("mailto:pat@example.test?subject=100%", out var d));
        Assert.Equal("100%", d.Subject);
    }
}
