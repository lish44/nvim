#!/usr/bin/env bash
# 生成第 2 层自检用的示例项目（Go 模块 + C# 解决方案），默认放到 /tmp/nvt。
set -euo pipefail
NVT="${NVT:-/tmp/nvt}"
mkdir -p "$NVT/go-sample" "$NVT/cs-sample" "$NVT/misc"

cd "$NVT/go-sample"
cat > go.mod <<'EOF'
module example.com/sample

go 1.22
EOF
cat > main.go <<'EOF'
package main

import "fmt"

func Add(a, b int) int {
	return a + b
}

func main() {
	x := Add(1, 2)
	fmt.Println("sum", x)
	Foo()
}
EOF
# 同一个包的另一个文件：确认调试按包编译，而不是只编译当前文件
cat > foo.go <<'EOF'
package main

import "fmt"

func Foo() {
	fmt.Println("foo")
}
EOF
cat > main_test.go <<'EOF'
package main

import "testing"

func TestAdd(t *testing.T) {
	if Add(1, 2) != 3 {
		t.Fatal("bad")
	}
}

func TestAddZero(t *testing.T) {
	if Add(0, 0) != 0 {
		t.Fatal("bad")
	}
}
EOF
[ -d .git ] || git init -q .

cd "$NVT/cs-sample"
if [ ! -d App ]; then
  dotnet new sln -n Sample -o . >/dev/null
  dotnet new console -n App -o App >/dev/null
  dotnet new xunit -n App.Tests -o App.Tests >/dev/null
  rm -f App.Tests/UnitTest1.cs
  dotnet sln add App/App.csproj App.Tests/App.Tests.csproj >/dev/null
  dotnet add App.Tests reference App/App.csproj >/dev/null
fi
cat > App/Program.cs <<'EOF'
namespace App;

public static class Calc
{
    public static int Add(int a, int b) => a + b;
}

public static class Program
{
    public static void Main()
    {
        var x = Calc.Add(1, 2);
        System.Console.WriteLine($"sum {x}");
    }
}
EOF
cat > App.Tests/CalcTests.cs <<'EOF'
namespace App.Tests;

public class CalcTests
{
    [Fact]
    public void AddWorks()
    {
        Assert.Equal(3, App.Calc.Add(1, 2));
    }

    [Fact]
    public void AddZero()
    {
        Assert.Equal(0, App.Calc.Add(0, 0));
    }
}
EOF
[ -d .git ] || git init -q .
dotnet build -v q >/dev/null
# 被中断的调试会话留下的 delve 二进制
rm -f "$NVT"/go-sample/__debug_bin*

echo "fixtures ready in $NVT"
