local EmberWatcher = require(Shared.Config.EmberWatcher)

describe("EmberWatcher names", function()
	it("names the Brute the Ember Watcher, with 'an'", function()
		expect(EmberWatcher.displayName("Brute")).toBe("Ember Watcher")
		expect(EmberWatcher.withArticle("Brute")).toBe("an Ember Watcher")
	end)

	it("leaves the other Hollows' names alone", function()
		expect(EmberWatcher.withArticle("Stalker")).toBe("a Stalker")
		expect(EmberWatcher.withArticle("Crawler")).toBe("a Crawler")
	end)
end)
