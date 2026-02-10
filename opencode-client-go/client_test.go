package main

import (
	"testing"
)

func TestCopyFolderCommand(t *testing.T) {
	client := NewClient("http://127.0.0.1:4096")

	// Get projects
	projects, err := client.GetProjects()
	if err != nil {
		t.Fatalf("Failed to get projects: %v", err)
	}

	if len(projects) == 0 {
		t.Fatal("No projects found")
	}

	project := projects[0]
	t.Logf("Using project: %s (%s)", project.Name, project.ID)

	// Create session
	session, err := client.CreateSession(project.ID)
	if err != nil {
		t.Fatalf("Failed to create session: %v", err)
	}
	t.Logf("Created session: %s", session.ID)

	// Send message
	message := "what is the command line to copy folder from one to another"
	t.Logf("Sending message: %s", message)

	resp, err := client.SendMessage(session.ID, message)
	if err != nil {
		t.Fatalf("Failed to send message: %v", err)
	}

	if resp.Content == "" {
		t.Error("Response content is empty")
	}

	t.Logf("\nResponse from OpenCode:\n%s", resp.Content)

	// Get conversation history
	messages, err := client.GetMessages(session.ID)
	if err != nil {
		t.Fatalf("Failed to get messages: %v", err)
	}

	if len(messages) < 2 {
		t.Errorf("Expected at least 2 messages, got %d", len(messages))
	}

	t.Logf("\n--- Conversation History (%d messages) ---", len(messages))
	for _, msg := range messages {
		t.Logf("[%s] %s", msg.Role, msg.Content)
	}
}
