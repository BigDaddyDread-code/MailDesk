using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Text;

namespace MailDesk.App.Services;

/// <summary>
/// Lets a second launch of MailDesk hand its command line (a mailto: link, or nothing) to the copy already
/// running, then exit. The pipe is CurrentUserOnly, so only the same Windows user in the same session can
/// talk to it, and a message is at most 64 KB of text that is only ever parsed as a mailto link.
/// </summary>
public sealed class InstanceChannel : IDisposable
{
    public const string Activate = "activate";
    private const int MaxChars = 64 * 1024;
    private readonly CancellationTokenSource _cts = new();

    private static string PipeName => $"MailDesk.{Environment.UserName}.{Process.GetCurrentProcess().SessionId}";

    /// <summary>Sends one message to the running instance. False if none is listening.</summary>
    public static bool TrySend(string message)
    {
        try
        {
            using var client = new NamedPipeClientStream(".", PipeName, PipeDirection.Out, PipeOptions.CurrentUserOnly);
            client.Connect(3000);
            var bytes = Encoding.UTF8.GetBytes(message.Length > MaxChars ? message[..MaxChars] : message);
            client.Write(bytes, 0, bytes.Length);
            client.Flush();
            return true;
        }
        catch (Exception ex) when (ex is IOException or TimeoutException or UnauthorizedAccessException)
        {
            return false;
        }
    }

    /// <summary>Starts listening in the background; <paramref name="onMessage"/> runs on a worker thread.</summary>
    public void Listen(Action<string> onMessage) => _ = Task.Run(() => LoopAsync(onMessage));

    private async Task LoopAsync(Action<string> onMessage)
    {
        while (!_cts.IsCancellationRequested)
        {
            try
            {
                await using var server = new NamedPipeServerStream(PipeName, PipeDirection.In, 1, PipeTransmissionMode.Byte,
                    PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly);
                await server.WaitForConnectionAsync(_cts.Token);
                using var reader = new StreamReader(server, Encoding.UTF8);
                var buffer = new char[MaxChars];
                var total = 0;
                int read;
                while (total < MaxChars && (read = await reader.ReadAsync(buffer.AsMemory(total, MaxChars - total), _cts.Token)) > 0)
                    total += read;
                onMessage(new string(buffer, 0, total));
            }
            catch (OperationCanceledException) { break; }
            catch (IOException) { await Task.Delay(250); }
        }
    }

    public void Dispose() => _cts.Cancel();
}
