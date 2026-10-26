using Microsoft.Extensions.Hosting;
using SecureChat.Server;

var builder = ServerHost.CreateBuilder(args);
using var host = builder.Build();
await ServerHost.InitializeAsync(host.Services);
await host.RunAsync();
