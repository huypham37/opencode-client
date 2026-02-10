package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"sync"
	"time"
)

type Client struct {
	baseURL    string
	httpClient *http.Client
	config     *Config
	directory  string
}

type Project struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Worktree string `json:"worktree"`
}

type Session struct {
	ID        string    `json:"id"`
	ProjectID string    `json:"projectId"`
	CreatedAt time.Time `json:"createdAt"`
}

type Message struct {
	ID        string                 `json:"id"`
	SessionID string                 `json:"sessionID"`
	Role      string                 `json:"role"`
	Content   string                 `json:"-"`
	Metadata  map[string]interface{} `json:"metadata,omitempty"`
}

type Part struct {
	Type  string                 `json:"type"`
	Text  string                 `json:"text,omitempty"`
	Tool  string                 `json:"tool,omitempty"`
	State map[string]interface{} `json:"state,omitempty"`
}

type SSEEvent struct {
	Type       string                 `json:"type"`
	Properties map[string]interface{} `json:"properties,omitempty"`
}

type MessageWithParts struct {
	Info  Message `json:"info"`
	Parts []Part  `json:"parts"`
}

type CreateSessionRequest struct {
	ProjectID string `json:"projectId"`
}

type SendMessageRequest struct {
	Content string `json:"content"`
}

func NewClient(baseURL string) *Client {
	config := DefaultConfig()
	if baseURL != "" {
		config.Server.BaseURL = baseURL
	}
	return &Client{
		baseURL: config.Server.BaseURL,
		httpClient: &http.Client{
			Timeout: time.Duration(config.Server.Timeout) * time.Second,
		},
		config: config,
	}
}

func NewClientWithConfig(config *Config) *Client {
	return &Client{
		baseURL: config.Server.BaseURL,
		httpClient: &http.Client{
			Timeout: time.Duration(config.Server.Timeout) * time.Second,
		},
		config: config,
	}
}

func NewClientWithDirectory(config *Config, directory string) *Client {
	return &Client{
		baseURL: config.Server.BaseURL,
		httpClient: &http.Client{
			Timeout: time.Duration(config.Server.Timeout) * time.Second,
		},
		config:    config,
		directory: directory,
	}
}

func (c *Client) GetProjects() ([]Project, error) {
	resp, err := c.httpClient.Get(c.baseURL + "/project")
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	var projects []Project
	if err := json.NewDecoder(resp.Body).Decode(&projects); err != nil {
		return nil, err
	}
	return projects, nil
}

func (c *Client) CreateSession() (*Session, error) {
	body, err := json.Marshal(map[string]interface{}{})
	if err != nil {
		return nil, err
	}

	url := c.baseURL + "/session"
	if c.directory != "" {
		url += "?directory=" + c.directory
	}

	resp, err := c.httpClient.Post(url, "application/json", bytes.NewBuffer(body))
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	var session Session
	if err := json.NewDecoder(resp.Body).Decode(&session); err != nil {
		return nil, err
	}
	return &session, nil
}

func (c *Client) SendMessage(sessionID, content string) (*Message, error) {
	payload := map[string]interface{}{
		"model": map[string]string{
			"providerID": c.config.Model.ProviderID,
			"modelID":    c.config.Model.ModelID,
		},
		"parts": []map[string]string{
			{"type": "text", "text": content},
		},
	}

	if c.config.Model.Agent != "" {
		payload["agent"] = c.config.Model.Agent
	}
	body, err := json.Marshal(payload)
	if err != nil {
		return nil, err
	}

	// Get initial message count
	beforeMessages, err := c.GetMessages(sessionID)
	if err != nil {
		return nil, err
	}
	initialCount := len(beforeMessages)

	url := fmt.Sprintf("%s/session/%s/message", c.baseURL, sessionID)
	if c.directory != "" {
		url += "?directory=" + c.directory
	}

	resp, err := c.httpClient.Post(url, "application/json", bytes.NewBuffer(body))
	if err != nil {
		return nil, err
	}
	resp.Body.Close()

	// Poll for new assistant message
	for i := 0; i < c.config.Behavior.MaxRetries; i++ {
		time.Sleep(time.Duration(c.config.Behavior.PollInterval) * time.Second)
		messages, err := c.GetMessages(sessionID)
		if err != nil {
			continue
		}
		if len(messages) > initialCount+1 {
			// Find the assistant's response
			for j := len(messages) - 1; j >= 0; j-- {
				if messages[j].Role == "assistant" {
					return &messages[j], nil
				}
			}
		}
	}

	return nil, fmt.Errorf("timeout waiting for response")
}

func (c *Client) GetMessages(sessionID string) ([]Message, error) {
	url := fmt.Sprintf("%s/session/%s/message", c.baseURL, sessionID)
	if c.directory != "" {
		url += "?directory=" + c.directory
	}
	resp, err := c.httpClient.Get(url)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	var result []MessageWithParts
	if err := json.NewDecoder(resp.Body).Decode(&result); err != nil {
		return nil, err
	}

	messages := make([]Message, len(result))
	for i, r := range result {
		messages[i] = r.Info
		// Combine all text parts into Content
		var textContent string
		for _, part := range r.Parts {
			if part.Type == "text" {
				textContent += part.Text
			}
		}
		messages[i].Content = textContent
	}
	return messages, nil
}

type ToolCallback func(tool string, status string, title string)
type TextCallback func(text string)

func (c *Client) SendMessageStreaming(ctx context.Context, sessionID, content string, onTool ToolCallback, onText TextCallback) error {
	// Connect to SSE event stream
	eventURL := c.baseURL + "/event"
	if c.directory != "" {
		eventURL += "?directory=" + c.directory
	}

	req, err := http.NewRequestWithContext(ctx, "GET", eventURL, nil)
	if err != nil {
		return err
	}
	req.Header.Set("Accept", "text/event-stream")

	eventResp, err := c.httpClient.Do(req)
	if err != nil {
		return err
	}
	defer eventResp.Body.Close()

	var wg sync.WaitGroup
	done := make(chan struct{})
	var finalText string
	seenTools := make(map[string]bool)

	// Start listening to events
	wg.Add(1)
	go func() {
		defer wg.Done()
		scanner := bufio.NewScanner(eventResp.Body)
		for scanner.Scan() {
			select {
			case <-done:
				return
			default:
			}

			line := scanner.Text()
			if !strings.HasPrefix(line, "data: ") {
				continue
			}
			data := strings.TrimPrefix(line, "data: ")

			var event SSEEvent
			if err := json.Unmarshal([]byte(data), &event); err != nil {
				continue
			}

			switch event.Type {
			case "message.part.updated":
				if props := event.Properties; props != nil {
					if part, ok := props["part"].(map[string]interface{}); ok {
						partType, _ := part["type"].(string)
						if partType == "tool" {
							tool, _ := part["tool"].(string)
							if state, ok := part["state"].(map[string]interface{}); ok {
								status, _ := state["status"].(string)
								title, _ := state["title"].(string)
								callID, _ := part["callID"].(string)
								key := callID + status
								if !seenTools[key] {
									seenTools[key] = true
									if onTool != nil {
										onTool(tool, status, title)
									}
								}
							}
						} else if partType == "text" {
							if text, ok := part["text"].(string); ok {
								finalText = text
							}
						}
					}
				}
			case "session.status":
				if props := event.Properties; props != nil {
					if statusObj, ok := props["status"].(map[string]interface{}); ok {
						if t, ok := statusObj["type"].(string); ok && t == "idle" {
							close(done)
							return
						}
					}
				}
			}
		}
	}()

	// Send the message
	payload := map[string]interface{}{
		"model": map[string]string{
			"providerID": c.config.Model.ProviderID,
			"modelID":    c.config.Model.ModelID,
		},
		"parts": []map[string]string{
			{"type": "text", "text": content},
		},
	}
	if c.config.Model.Agent != "" {
		payload["agent"] = c.config.Model.Agent
	}

	body, err := json.Marshal(payload)
	if err != nil {
		return err
	}

	url := fmt.Sprintf("%s/session/%s/message", c.baseURL, sessionID)
	if c.directory != "" {
		url += "?directory=" + c.directory
	}

	resp, err := c.httpClient.Post(url, "application/json", bytes.NewBuffer(body))
	if err != nil {
		return err
	}
	resp.Body.Close()

	// Wait for completion
	select {
	case <-done:
	case <-time.After(time.Duration(c.config.Behavior.MaxRetries*c.config.Behavior.PollInterval) * time.Second):
	case <-ctx.Done():
	}

	wg.Wait()

	if onText != nil && finalText != "" {
		onText(finalText)
	}

	return nil
}
