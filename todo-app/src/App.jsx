import { useState, useEffect, useCallback } from 'react';

const STORAGE_KEY = 'todo-app-tasks';

const loadTasks = () => {
  try {
    const raw = window.localStorage.getItem(STORAGE_KEY);
    return raw ? JSON.parse(raw) : [];
  } catch {
    return [];
  }
};

const FILTERS = { all: 'All', active: 'Active', completed: 'Completed' };

export default function App() {
  const [tasks, setTasks] = useState([]);
  const [filter, setFilter] = useState('all');
  const [text, setText] = useState('');

  useEffect(() => {
    window.localStorage.setItem(STORAGE_KEY, JSON.stringify(tasks));
  }, [tasks]);

  useEffect(() => {
    setTasks(loadTasks());
  }, []);

  const addTask = useCallback(
    (e) => {
      e.preventDefault();
      const value = text.trim();
      if (!value) return;
      const newTask = { id: crypto.randomUUID(), text: value, completed: false };
      setTasks((prev) => [newTask, ...prev]);
      setText('');
    },
    [text]
  );

  const toggleTask = useCallback((id) => {
    setTasks((prev) =>
      prev.map((t) => (t.id === id ? { ...t, completed: !t.completed } : t))
    );
  }, []);

  const deleteTask = useCallback((id) => {
    setTasks((prev) => prev.filter((t) => t.id !== id));
  }, []);

  const filtered = tasks.filter((t) => {
    if (filter === 'active') return !t.completed;
    if (filter === 'completed') return t.completed;
    return true;
  });

  const counts = {
    all: tasks.length,
    active: tasks.filter((t) => !t.completed).length,
    completed: tasks.filter((t) => t.completed).length,
  };

  return (
    <div className="app">
      <header className="header">
        <h1>Task Tracker</h1>
      </header>

      <form className="add-form" onSubmit={addTask}>
        <input
          className="add-input"
          type="text"
          placeholder="Add a new task…"
          value={text}
          onChange={(e) => setText(e.target.value)}
          autoFocus
        />
        <button className="add-btn" type="submit" disabled={!text.trim()}>
          Add
        </button>
      </form>

      <nav className="filters">
        {Object.entries(FILTERS).map(([key, label]) => (
          <button
            key={key}
            className={`filter-btn ${filter === key ? 'active' : ''}`}
            onClick={() => setFilter(key)}
          >
            {label} <span className="count">({counts[key]})</span>
          </button>
        ))}
      </nav>

      <ul className="task-list">
        {filtered.length === 0 ? (
          <li className="empty">
            {filter === 'all'
              ? 'No tasks yet. Add one above!'
              : filter === 'active'
              ? 'No active tasks.'
              : 'No completed tasks.'}
          </li>
        ) : (
          filtered.map((task) => (
            <li key={task.id} className={`task-item ${task.completed ? 'done' : ''}`}>
              <label className="task-checkbox">
                <input
                  type="checkbox"
                  checked={task.completed}
                  onChange={() => toggleTask(task.id)}
                />
                <span className="checkmark"></span>
                <span className="task-text">{task.text}</span>
              </label>
              <button className="delete-btn" onClick={() => deleteTask(task.id)} aria-label="Delete task">
                &times;
              </button>
            </li>
          ))
        )}
      </ul>

      {tasks.length > 0 && (
        <footer className="footer">
          <span className="footer-text">
            {counts.active} item{counts.active !== 1 ? 's' : ''} left
          </span>
          <button className="clear-btn" onClick={() => setTasks((prev) => prev.filter((t) => !t.completed))}>
            Clear completed
          </button>
        </footer>
      )}
    </div>
  );
}
