prova.test("a package passed through the packages input resolves", function(t)
  t:expect(require("fixture").answer):equals(42)
end)
