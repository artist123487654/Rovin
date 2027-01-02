# Rovin in use

[Rovin](../README.en.md) filters RSS feeds according to what you are working on. A research agent can open the original articles, record evidence and come back to a question later. These examples show what a reader actually gets from that process.

## Finding an idea outside your field

While building a document editor, Rovin’s developer told the agent about the project. An IDE for lawyers turned up in the feed. The agent connected the two projects and suggested technical approaches the developer could study for the editor. Legal software had never been on the developer’s search list.

**Try it with your own project.** Describe one problem you are solving and give the agent a reason to look outside your field. Here is an example prompt for the editor.

> I’m building a document editor. Watch for tools that help people review long documents, including software for lawyers and researchers. When you find one, show me the original source and explain which part of its design might transfer to my project.

## Turning a news story into a test for your own app

During testing for the 0.1.4 beta, we gave a fresh English-language host a fictional reader profile. This reader maintained desktop and mobile software for a small team and cared about reliability and model costs. We used real feeds and live models.

| Stage | Result from one run |
| --- | --- |
| Collection | 119 articles from 12 of the 20 default feeds |
| AI filtering with Qwen Flash | 12 articles kept for research |
| Research with DeepSeek Flash | Three original articles opened, three highlights, one daily brief and two leads to investigate |

One lead came from [a TechNews report about Intel telemetry](https://technews.tw/2027/01/01/intel-cip/). The agent suggested measuring the reader’s own Windows app for 24 hours. How much data does it write to SQLite? Does it batch writes? Does it log full command-line arguments?

That gave the reader a concrete test to run. The agent also noted that a single developer’s measurements leave open questions about the cause and the impact on disk wear.

The research notes flagged two potentially relevant stories that screening had discarded. If you suspect a blind spot, ask the agent to review a sample of skipped articles before changing your filters. Results depend on the sources, models and interests you choose.

## Trying this on your host

1. [Install Rovin](install.en.md) on Windows or Linux. Android connects to that host.
2. [Configure the models and schedule](guide.en.md). Automatic collection starts paused. Give screening a short list of interests and put the longer project context in *About Me*.
3. Open the first brief and compare a highlight with its source. Ask what would change the agent’s assessment and when to check again.

If you use a cloud model, review [what the provider receives](privacy.en.md) before sharing project details. See [running costs](faq.en.md#2-running-costs-and-resource-footprint) for sample estimates.
