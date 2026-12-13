#!/usr/bin/perl
# 命令通道（macOS 兜底版，系统自带 perl 即可运行，协议与 agent.py 完全一致）
#   HELLO <token> / PING / EXEC <b64 cmd> <timeout>
use strict;
use warnings;
use IO::Socket::INET;
use MIME::Base64 qw(encode_base64 decode_base64);
use POSIX qw(:sys_wait_h);

my ($port, $bind, $root) = (2223, '127.0.0.1', '/usr/local/syshost');
my @argv = @ARGV;
while (@argv) {
    my $a = shift @argv;
    if    ($a eq '--port' && @argv) { $port = shift @argv }
    elsif ($a eq '--bind' && @argv) { $bind = shift @argv }
    elsif ($a eq '--root' && @argv) { $root = shift @argv }
}
my $token = '';
if (open(my $tf, '<', "$root/agent.token")) { local $/; $token = <$tf>; close $tf; $token =~ s/\s+//g }
my $logf = "$root/agent.log";
sub logmsg { open(my $lf, '>>', $logf) or return; printf $lf "%s %s\n", scalar(localtime), $_[0]; close $lf }

sub run_cmd {
    my ($cmd, $timeout) = @_;
    $timeout = 300 unless $timeout && $timeout =~ /^\d+$/ && $timeout > 0;
    my $tmp = "/tmp/.fzh-agent-$$-" . int(rand(100000));
    my $pid = fork();
    return (127, "fork failed\n") unless defined $pid;
    if ($pid == 0) {
        setpgrp(0, 0);
        open(STDOUT, '>', $tmp) or POSIX::_exit(127);
        open(STDERR, '>&', \*STDOUT) or POSIX::_exit(127);
        exec('/bin/sh', '-c', $cmd);
        POSIX::_exit(127);
    }
    my $deadline = time() + $timeout;
    my $rc;
    my $timed_out = 0;
    while (1) {
        my $r = waitpid($pid, WNOHANG);
        if ($r == $pid) { $rc = $? >> 8; last }
        if (time() > $deadline) {
            $timed_out = 1;
            kill 'KILL', -$pid;
            kill 'KILL', $pid;
            waitpid($pid, 0);
            $rc = 124;
            last;
        }
        select(undef, undef, undef, 0.1);
    }
    my $out = '';
    if (open(my $of, '<', $tmp)) { local $/; $out = <$of> // ''; close $of }
    unlink $tmp;
    $out .= "\n[timeout ${timeout}s, process tree killed]\n" if $timed_out;
    return ($rc, $out);
}

my $srv = IO::Socket::INET->new(LocalAddr => $bind, LocalPort => $port, Proto => 'tcp',
                                Listen => 8, ReuseAddr => 1) or die "listen failed: $!";
logmsg("listening $bind:$port");

while (my $c = $srv->accept) {
    $c->autoflush(1);
    my $authed = ($token eq '') ? 0 : 0;
    while (defined(my $line = <$c>)) {
        $line =~ s/[\r\n]+$//;
        next unless length $line;
        my ($cmd, @rest) = split / /, $line;
        $cmd = uc($cmd // '');
        if ($token ne '' && !$authed && $cmd ne 'HELLO') { print $c "NOAUTH\n"; last }
        if ($cmd eq 'HELLO') {
            if ($token ne '' && ((!@rest) || $rest[0] ne $token)) { print $c "NOAUTH\n"; last }
            $authed = 1;
            print $c "READY agent1\n";
        } elsif ($cmd eq 'PING') {
            print $c "PONG\n";
        } elsif ($cmd eq 'EXEC') {
            unless (@rest) { print $c "ERR usage\n"; next }
            my $shell = decode_base64($rest[0]);
            logmsg("exec " . substr($shell =~ s/\n/ /gr, 0, 160));
            my ($rc, $out) = run_cmd($shell, $rest[1]);
            while (length $out) {
                my $chunk = substr($out, 0, 3000, '');
                my $b = encode_base64($chunk, '');
                $b =~ s/\n//g;
                print $c "CHUNK $b\n";
            }
            print $c "EXIT $rc\n";
        } else {
            print $c "ERR unknown $cmd\n";
        }
    }
    close $c;
}
