# Builds the homepage "Research Interests" bars from the bibliography.
#
# Counts how many papers carry each keyword (the `keywords` field in the bib
# file, case-insensitive) and exposes the most frequent ones as
# `site.data.research_interests`, each with:
#   title  - the keyword, as most often written, with a capital first letter
#   papers - number of papers with that keyword
#   score  - papers relative to the most frequent keyword, in percent
#   recent - up to `recent` papers with that keyword (title, venue, year, url,
#            selected): papers marked selected = {true} first, then the newest
#
# Ties are broken by the most recent paper using the keyword, then
# alphabetically. Configure under `research_interests:` in _config.yml:
#   count       - number of keywords to show (default 5)
#   last_years  - only count papers from the last N years, this year included
#   since_year  - only count papers from this year on (ignored if last_years is set)
#   exclude     - keywords to leave out
#   recent      - how many recent papers to list per keyword (default 3)
# The year window is taken from the date of the build, so it moves forward
# whenever the site is rebuilt.
require "bibtex"

module ResearchInterests
  class Generator < Jekyll::Generator
    safe true
    priority :low

    def generate(site)
      cfg = site.config["research_interests"] || {}
      count = (cfg["count"] || 5).to_i
      since =
        if cfg["last_years"]
          # rolling window, this year included: last_years 5 in 2026 counts 2022-2026
          Time.now.year - cfg["last_years"].to_i + 1
        elsif cfg["since_year"]
          cfg["since_year"].to_i
        end
      exclude = Array(cfg["exclude"]).map { |k| k.to_s.strip.downcase }
      recent = (cfg["recent"] || 3).to_i
      path = File.join(site.source, cfg["bibliography"] || "_bibliography/publications.bib")

      unless File.exist?(path)
        Jekyll.logger.warn "Research interests:", "#{path} not found"
        return
      end

      papers = Hash.new(0)
      latest = Hash.new(0)
      spellings = Hash.new { |h, k| h[k] = Hash.new(0) }
      entries = Hash.new { |h, k| h[k] = [] }

      BibTeX.open(path).data.grep(BibTeX::Entry).each_with_index do |entry, index|
        year = entry[:year].to_s.to_i
        next if since && year < since

        paper = {
          "title" => clean(entry[:title]),
          "venue" => clean(entry[:type]),
          "year" => year,
          "url" => [entry[:pdf], entry[:url], entry[:doi] && "https://doi.org/#{entry[:doi]}"]
            .map { |u| clean(u) }.find { |u| !u.empty? },
          "selected" => clean(entry[:selected]).downcase == "true",
          "order" => index,
        }

        keywords = entry[:keywords].to_s.split(",").map(&:strip).reject(&:empty?)
        keywords.uniq(&:downcase).each do |kw|
          key = kw.downcase
          next if exclude.include?(key)

          papers[key] += 1
          latest[key] = [latest[key], year].max
          spellings[key][kw] += 1
          entries[key] << paper
        end
      end

      top = papers.keys.sort_by { |k| [-papers[k], -latest[k], k] }.first(count)
      max = top.empty? ? 1 : papers[top.first]

      site.data["research_interests"] = top.map do |key|
        label = spellings[key].max_by { |_, n| n }.first
        {
          "title" => label[0].upcase + label[1..-1],
          "papers" => papers[key],
          "score" => (100.0 * papers[key] / max).round,
          "recent" => entries[key]
            .sort_by { |p| [p["selected"] ? 0 : 1, -p["year"], p["order"]] }.first(recent)
            .sort_by { |p| [-p["year"], p["order"]] }
            .map { |p| p.reject { |k, _| k == "order" } },
        }
      end
    end

    private

    # Plain text from a BibTeX value: drop braces, unescape \_ and squeeze spaces.
    def clean(value)
      value.to_s.gsub(/[{}]/, "").gsub("\\_", "_").gsub(/\s+/, " ").strip
    end
  end
end
