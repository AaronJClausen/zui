"""Prints where one compilation spends its time, by declaration and by file.

    zig build test-unit-2 --verbose 2>&1 | grep -- '-Mroot=[^ ]*zui_widgets.zig'
    python3 tools/time_report.py -- <that command>
    python3 tools/time_report.py --top 10 --sema-only -- <that command>

`zig build --time-report` shows the same numbers only in its web interface.
This drives the compiler itself, as the build runner does, through
`--listen=-`, and reads the report it sends; the report makes the
compiler rebuild, so a cached compilation is measured too. Should the
compiler crash writing a binary, `--sema-only` skips code generation.
"""

import argparse
import dataclasses
import struct
import subprocess
import sys

EXIT = 0
UPDATE = 1

ERROR_BUNDLE = 1
EMIT_DIGEST = 2
TIME_REPORT = 11

STATS_FORMAT = "<4I9Q"
COUNTS_FORMAT = "<4I"
DECLARATION_FORMAT = "<IIQQQ"


@dataclasses.dataclass
class Declaration:
    name: str
    file: str
    analyses: int
    sema_ns: int
    codegen_ns: int
    link_ns: int

    @property
    def total_ns(self):
        return self.sema_ns + self.codegen_ns + self.link_ns


@dataclasses.dataclass
class Report:
    generic_instances: int
    inline_calls: int
    cpu_sema_ns: int
    cpu_codegen_ns: int
    cpu_link_ns: int
    declarations: list


class CompilerProcess:
    def __init__(self, command):
        self.process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE)

    def send(self, tag):
        self.process.stdin.write(struct.pack("<II", tag, 0))
        self.process.stdin.flush()

    def receive(self):
        tag, length = struct.unpack("<II", self.read_exactly(8))
        return tag, self.read_exactly(length)

    def read_exactly(self, length):
        received = b""
        while len(received) < length:
            chunk = self.process.stdout.read(length - len(received))
            if not chunk:
                sys.exit(f"time_report: the compiler exited with {self.process.wait()} before it finished")
            received += chunk
        return received

    def finish(self):
        self.send(EXIT)
        self.process.stdin.close()
        return self.process.wait()


def compile_with_report(command):
    compiler = CompilerProcess([argument for argument in command if argument != "--listen=-"] + ["--listen=-", "--time-report"])
    compiler.send(UPDATE)
    report_body = None
    while True:
        tag, body = compiler.receive()
        if tag == ERROR_BUNDLE:
            compiler.finish()
            sys.exit("time_report: the compilation failed; run the command without this tool to see its errors")
        if tag == TIME_REPORT:
            report_body = body
        if tag == EMIT_DIGEST:
            break
    compiler.finish()
    if report_body is None:
        sys.exit("time_report: the compiler sent no report")
    return parse_report(report_body)


def parse_report(body):
    stats = struct.unpack_from(STATS_FORMAT, body, 0)
    offset = struct.calcsize(STATS_FORMAT)
    llvm_pass_timings_length, file_count, declaration_count, _ = struct.unpack_from(COUNTS_FORMAT, body, offset)
    offset += struct.calcsize(COUNTS_FORMAT) + llvm_pass_timings_length
    files = []
    for _ in range(file_count):
        name, offset = read_terminated(body, offset)
        files.append(name)
    declarations = []
    for _ in range(declaration_count):
        name, offset = read_terminated(body, offset)
        file_index, analyses, sema_ns, codegen_ns, link_ns = struct.unpack_from(DECLARATION_FORMAT, body, offset)
        offset += struct.calcsize(DECLARATION_FORMAT)
        declarations.append(Declaration(name, files[file_index], analyses, sema_ns, codegen_ns, link_ns))
    _, _, generic_instances, inline_calls, _, _, cpu_sema_ns, cpu_codegen_ns, cpu_link_ns, *_ = stats
    return Report(generic_instances, inline_calls, cpu_sema_ns, cpu_codegen_ns, cpu_link_ns, declarations)


def read_terminated(body, offset):
    end = body.index(b"\0", offset)
    return body[offset:end].decode(), end + 1


def seconds(nanoseconds):
    return f"{nanoseconds / 1e9:8.2f} s"


def print_report(report, top, sema_only):
    def cost(declaration):
        return declaration.sema_ns if sema_only else declaration.total_ns

    print(f"semantic analysis {seconds(report.cpu_sema_ns)}, code generation {seconds(report.cpu_codegen_ns)}, linking {seconds(report.cpu_link_ns)} of CPU time")
    print(f"{report.generic_instances} generic instances, {report.inline_calls} inline calls")
    print("\nslowest declarations, with the times each was analysed; comptime work is charged to its caller:")
    for declaration in sorted(report.declarations, key=cost, reverse=True)[:top]:
        print(f"{seconds(cost(declaration))}  x{declaration.analyses:<6} {declaration.file}: {declaration.name}")
    cost_by_file = {}
    for declaration in report.declarations:
        cost_by_file[declaration.file] = cost_by_file.get(declaration.file, 0) + cost(declaration)
    print("\nslowest files:")
    for file, file_cost in sorted(cost_by_file.items(), key=lambda item: item[1], reverse=True)[:top]:
        print(f"{seconds(file_cost)}  {file}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--top", type=int, default=25, help="how many declarations and files to list")
    parser.add_argument("--sema-only", action="store_true", help="rank by semantic analysis alone, and skip code generation with -fno-emit-bin")
    parser.add_argument("command", nargs=argparse.REMAINDER, help="the compiler's command, after --")
    arguments = parser.parse_args()
    command = arguments.command[1:] if arguments.command[:1] == ["--"] else arguments.command
    if not command:
        parser.error("give the compiler's command after --")
    if arguments.sema_only:
        command = command + ["-fno-emit-bin"]
    print_report(compile_with_report(command), arguments.top, arguments.sema_only)


if __name__ == "__main__":
    main()
