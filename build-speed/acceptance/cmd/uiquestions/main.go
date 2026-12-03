// Command uiquestions prints the named questions of a question file as JSON,
// for the Playwright and XCUITest suites.
package main

import (
	"encoding/json"
	"flag"
	"log"
	"os"
	"slices"
	"strings"

	"gopkg.in/yaml.v3"
)

type uiQuestion struct {
	ID             string   `json:"id" yaml:"id"`
	Question       string   `json:"question" yaml:"question"`
	MustContain    []string `json:"must_contain" yaml:"-"`
	MustContainAny []string `json:"must_contain_any" yaml:"-"`
	OrderID        string   `json:"order_id,omitempty" yaml:"-"`
}

func main() {
	path := flag.String("questions", "", "question file")
	ids := flag.String("ids", "", "comma-separated question ids")
	flag.Parse()

	data, err := os.ReadFile(*path)
	if err != nil {
		log.Fatalf("reading questions: %v", err)
	}
	var file struct {
		Questions []struct {
			ID       string `yaml:"id"`
			Question string `yaml:"question"`
			Expect   struct {
				MustContain    []string `yaml:"must_contain"`
				MustContainAny []string `yaml:"must_contain_any"`
				ToolCalled     *struct {
					Args map[string]string `yaml:"args"`
				} `yaml:"tool_called"`
			} `yaml:"expect"`
		} `yaml:"questions"`
	}
	if err := yaml.Unmarshal(data, &file); err != nil {
		log.Fatalf("parsing questions: %v", err)
	}
	want := strings.Split(*ids, ",")
	out := []uiQuestion{}
	for _, q := range file.Questions {
		if !slices.Contains(want, q.ID) {
			continue
		}
		u := uiQuestion{ID: q.ID, Question: q.Question, MustContain: q.Expect.MustContain, MustContainAny: q.Expect.MustContainAny}
		if q.Expect.ToolCalled != nil {
			u.OrderID = q.Expect.ToolCalled.Args["order_id"]
		}
		out = append(out, u)
	}
	if len(out) != len(want) {
		log.Fatalf("found %d of the %d questions %s", len(out), len(want), *ids)
	}
	if err := json.NewEncoder(os.Stdout).Encode(out); err != nil {
		log.Fatal(err)
	}
}
